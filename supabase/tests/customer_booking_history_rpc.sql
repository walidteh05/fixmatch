-- Customer Booking History RPC contract and authorization regression suite.
-- Synthetic fixtures live in this transaction and are always rolled back.
BEGIN;
SELECT plan(18);

DO $fixture$
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id IN (
       '98500000-0000-4000-8000-000000000001'::uuid,
       '98500000-0000-4000-8000-000000000002'::uuid,
       '98500000-0000-4000-8000-000000000003'::uuid)
       OR email LIKE 'booking-history-v1-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.profiles WHERE id IN (
       '98500000-0000-4000-8000-000000000001'::uuid,
       '98500000-0000-4000-8000-000000000002'::uuid,
       '98500000-0000-4000-8000-000000000003'::uuid))
     OR EXISTS (SELECT 1 FROM public.technician_profiles
       WHERE profile_id = '98500000-0000-4000-8000-000000000003'::uuid)
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE
       id IN ('98600000-0000-4000-8000-000000000001'::uuid,
              '98600000-0000-4000-8000-000000000002'::uuid)
       OR slug IN ('booking-history-v1-active','booking-history-v1-inactive')
       OR name IN ('Booking History Active Fixture','Booking History Inactive Fixture'))
     OR EXISTS (SELECT 1 FROM public.bookings WHERE id IN (
       '98700000-0000-4000-8000-000000000001'::uuid,
       '98700000-0000-4000-8000-000000000002'::uuid,
       '98700000-0000-4000-8000-000000000003'::uuid)) THEN
    RAISE EXCEPTION 'Customer Booking History fixture collision; no fixtures changed';
  END IF;

  INSERT INTO auth.users (
    id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data
  ) VALUES
    ('98500000-0000-4000-8000-000000000001','authenticated','authenticated',
     'booking-history-v1-customer-a@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"History Customer A","role":"customer"}'),
    ('98500000-0000-4000-8000-000000000002','authenticated','authenticated',
     'booking-history-v1-customer-b@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"History Customer B","role":"customer"}'),
    ('98500000-0000-4000-8000-000000000003','authenticated','authenticated',
     'booking-history-v1-technician@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"History Technician","role":"technician"}');

  INSERT INTO public.service_categories (id,name,slug,is_active) VALUES
    ('98600000-0000-4000-8000-000000000001',
     'Booking History Active Fixture','booking-history-v1-active',true),
    ('98600000-0000-4000-8000-000000000002',
     'Booking History Inactive Fixture','booking-history-v1-inactive',false);

  IF NOT EXISTS (SELECT 1 FROM public.profiles
      WHERE id='98500000-0000-4000-8000-000000000001' AND role='customer')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
      WHERE id='98500000-0000-4000-8000-000000000002' AND role='customer')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
      WHERE id='98500000-0000-4000-8000-000000000003' AND role='technician')
     OR NOT EXISTS (SELECT 1 FROM public.technician_profiles
      WHERE profile_id='98500000-0000-4000-8000-000000000003') THEN
    RAISE EXCEPTION 'Auth trigger did not create the expected history profiles';
  END IF;

  INSERT INTO public.bookings (
    id,customer_profile_id,technician_profile_id,service_category_id,
    address_label_snapshot,address_recipient_name_snapshot,address_phone_snapshot,
    address_line_snapshot,address_subdistrict_snapshot,address_district_snapshot,
    address_province_snapshot,address_postal_code_snapshot,scheduled_at,
    problem_description,status,created_at,status_updated_at
  ) VALUES (
    '98700000-0000-4000-8000-000000000001',
    '98500000-0000-4000-8000-000000000001',
    '98500000-0000-4000-8000-000000000003',
    '98600000-0000-4000-8000-000000000001',
    'Fixture Home','History Customer A','0800000201','1 History Road',
    'History Subdistrict','History District','History Province','10201',
    pg_catalog.now()+interval '2 days','Pending history fixture','pending',
    pg_catalog.now()-interval '2 days',pg_catalog.now()-interval '2 days'
  ), (
    '98700000-0000-4000-8000-000000000002',
    '98500000-0000-4000-8000-000000000001',
    '98500000-0000-4000-8000-000000000003',
    '98600000-0000-4000-8000-000000000002',
    'Fixture Home','History Customer A','0800000201','1 History Road',
    'History Subdistrict','History District','History Province','10201',
    pg_catalog.now()-interval '1 day','Completed history fixture','completed',
    pg_catalog.now()-interval '4 days',pg_catalog.now()-interval '12 hours'
  ), (
    '98700000-0000-4000-8000-000000000003',
    '98500000-0000-4000-8000-000000000002',
    '98500000-0000-4000-8000-000000000003',
    '98600000-0000-4000-8000-000000000001',
    'Fixture Home','History Customer B','0800000202','2 History Road',
    'History Subdistrict','History District','History Province','10202',
    pg_catalog.now()+interval '3 days','Customer B private fixture','pending',
    pg_catalog.now()-interval '1 day',pg_catalog.now()-interval '1 day'
  );

  UPDATE public.bookings
  SET accepted_at=pg_catalog.now()-interval '3 days',
      started_at=pg_catalog.now()-interval '2 days',
      completed_at=pg_catalog.now()-interval '12 hours'
  WHERE id='98700000-0000-4000-8000-000000000002';
END;
$fixture$;
SELECT pass('collision-guarded synthetic customer, technician, category and booking fixtures created');

SELECT ok(
  (SELECT p.prosecdef
      AND p.provolatile='s'
      AND p.pronargdefaults=1
      AND p.proconfig @> ARRAY['search_path=""']::text[]
      AND owner.rolname='postgres'
   FROM pg_catalog.pg_proc p
   JOIN pg_catalog.pg_roles owner ON owner.oid=p.proowner
   WHERE p.oid='public.get_customer_booking_history(uuid)'::regprocedure),
  'RPC is STABLE SECURITY DEFINER with empty search_path, default argument and postgres owner');

SELECT ok(
  pg_catalog.has_function_privilege('authenticated',
    'public.get_customer_booking_history(uuid)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('anon',
    'public.get_customer_booking_history(uuid)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('service_role',
    'public.get_customer_booking_history(uuid)','EXECUTE')
  AND NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_proc p
    CROSS JOIN LATERAL pg_catalog.aclexplode(
      COALESCE(p.proacl,pg_catalog.acldefault('f',p.proowner))
    ) acl
    WHERE p.oid='public.get_customer_booking_history(uuid)'::regprocedure
      AND acl.grantee=0
      AND acl.privilege_type='EXECUTE'
  ),
  'EXECUTE is granted only to authenticated, not PUBLIC, anon or service_role');

SELECT ok(
  NOT pg_catalog.has_column_privilege(
    'authenticated','public.bookings','problem_description','SELECT'),
  'history RPC does not require or add direct problem_description SELECT grant');
SELECT ok(
  (SELECT c.relrowsecurity FROM pg_catalog.pg_class c
   WHERE c.oid='public.bookings'::regclass),
  'existing bookings RLS remains enabled');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98500000-0000-4000-8000-000000000001',true);

SELECT is((SELECT pg_catalog.count(*)::integer
  FROM public.get_customer_booking_history(NULL)),2,
  'Customer A receives exactly their two bookings');
SELECT is((SELECT pg_catalog.count(*)::integer
  FROM public.get_customer_booking_history()),2,
  'omitting the optional booking ID returns all of the caller’s bookings');
SELECT results_eq(
  $$SELECT booking_id,technician_name,service_category_name,status
    FROM public.get_customer_booking_history(NULL) ORDER BY booking_id$$,
  $$VALUES
    ('98700000-0000-4000-8000-000000000001'::uuid,'History Technician',
     'Booking History Active Fixture','pending'),
    ('98700000-0000-4000-8000-000000000002'::uuid,'History Technician',
     'Booking History Inactive Fixture','completed')$$,
  'Customer A receives only their authorized rows with technician and category names');
SELECT is((SELECT pg_catalog.count(*)::integer
  FROM public.get_customer_booking_history(
    '98700000-0000-4000-8000-000000000001'::uuid)),1,
  'Customer can request one owned booking by ID');
SELECT is_empty($$SELECT * FROM public.get_customer_booking_history(
    '98700000-0000-4000-8000-000000000003'::uuid)$$,
  'Customer A cannot read Customer B booking by ID');
SELECT is((SELECT service_category_name
  FROM public.get_customer_booking_history(
    '98700000-0000-4000-8000-000000000002'::uuid)),
  'Booking History Inactive Fixture',
  'history retains the category name when its category is inactive');
SELECT results_eq(
  $$SELECT status FROM public.get_customer_booking_history(NULL)
    ORDER BY booking_id$$,
  $$VALUES ('pending'::text),('completed'::text)$$,
  'status values match the actual Booking workflow');
SELECT is_empty($$SELECT * FROM public.get_customer_booking_history(
    '00000000-0000-0000-0000-000000000000'::uuid)$$,
  'unknown booking ID returns no rows');

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98500000-0000-4000-8000-000000000002',true);
SELECT is((SELECT pg_catalog.count(*)::integer
  FROM public.get_customer_booking_history(NULL)),1,
  'Customer B receives only their own booking');
SELECT results_eq(
  $$SELECT booking_id,technician_name,service_category_name,status
    FROM public.get_customer_booking_history(NULL)$$,
  $$VALUES ('98700000-0000-4000-8000-000000000003'::uuid,
    'History Technician','Booking History Active Fixture','pending')$$,
  'Customer B history contains no Customer A data');

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98500000-0000-4000-8000-000000000003',true);
SELECT throws_ok($$SELECT * FROM public.get_customer_booking_history(NULL)$$,
  '42501',NULL,'technician role cannot call customer booking history');

SET LOCAL ROLE anon;
SELECT pg_catalog.set_config('request.jwt.claim.sub','',true);
SELECT throws_ok($$SELECT * FROM public.get_customer_booking_history(NULL)$$,
  '42501',NULL,'unauthenticated caller cannot execute history RPC');
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98500000-0000-4000-8000-000000000004',true);
SELECT throws_ok($$SELECT * FROM public.get_customer_booking_history(NULL)$$,
  '42501',NULL,'authenticated caller without a Customer profile is rejected');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
