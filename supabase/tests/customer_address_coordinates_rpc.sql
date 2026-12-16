-- Phase 2 customer-address coordinates and booking snapshot regression tests.
-- Run on the approved disposable Local database; all fixtures roll back.
BEGIN;
SELECT plan(35);

DO $fixture$
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id IN (
       '99410000-0000-4000-8000-000000000001'::uuid,
       '99410000-0000-4000-8000-000000000002'::uuid,
       '99410000-0000-4000-8000-000000000003'::uuid))
     OR EXISTS (SELECT 1 FROM auth.users WHERE email LIKE 'address-coords-v1-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE
       id = '99420000-0000-4000-8000-000000000001'::uuid
       OR slug = 'address-coords-v1-fixture'
       OR name = 'Address Coordinates Fixture')
     OR EXISTS (SELECT 1 FROM public.addresses WHERE id IN (
       '99430000-0000-4000-8000-000000000001'::uuid,
       '99430000-0000-4000-8000-000000000002'::uuid,
       '99430000-0000-4000-8000-000000000003'::uuid)) THEN
    RAISE EXCEPTION 'Phase 2 address fixture collision; no fixture rows were changed';
  END IF;

  INSERT INTO auth.users (id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
  VALUES
    ('99410000-0000-4000-8000-000000000001','authenticated','authenticated',
     'address-coords-v1-customer@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Coordinate Customer","role":"customer","phone":"0800000401"}'),
    ('99410000-0000-4000-8000-000000000002','authenticated','authenticated',
     'address-coords-v1-outsider@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Coordinate Outsider","role":"customer","phone":"0800000402"}'),
    ('99410000-0000-4000-8000-000000000003','authenticated','authenticated',
     'address-coords-v1-technician@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Coordinate Technician","role":"technician","phone":"0800000403"}');

  INSERT INTO public.service_categories (id, name, slug, is_active)
  VALUES ('99420000-0000-4000-8000-000000000001',
          'Address Coordinates Fixture', 'address-coords-v1-fixture', true);
  UPDATE public.technician_profiles
  SET status = 'approved', approved_at = pg_catalog.now()
  WHERE profile_id = '99410000-0000-4000-8000-000000000003';
  INSERT INTO public.technician_service_categories (technician_profile_id, category_id)
  VALUES ('99410000-0000-4000-8000-000000000003',
          '99420000-0000-4000-8000-000000000001');

  INSERT INTO public.addresses
    (id,user_id,label,recipient_name,phone,address_line,subdistrict,district,
     province,postal_code,is_default,latitude,longitude,updated_at)
  VALUES
    ('99430000-0000-4000-8000-000000000001',
     '99410000-0000-4000-8000-000000000001','Primary','Coordinate Customer',
     '0800000401','1 Coordinate Road','Fixture Subdistrict','Fixture District',
     'Fixture Province','10401',true,13.7563,100.5018,'2000-01-01 00:00:00+00'),
    ('99430000-0000-4000-8000-000000000002',
     '99410000-0000-4000-8000-000000000001','Legacy','Coordinate Customer',
     '0800000401','2 Coordinate Road','Fixture Subdistrict','Fixture District',
     'Fixture Province','10402',false,NULL,NULL,'2000-01-01 00:00:00+00'),
    ('99430000-0000-4000-8000-000000000003',
     '99410000-0000-4000-8000-000000000002','Outsider','Coordinate Outsider',
     '0800000402','3 Coordinate Road','Fixture Subdistrict','Fixture District',
     'Fixture Province','10403',true,13.7563,100.5018,'2000-01-01 00:00:00+00');
END;
$fixture$;
SELECT pass('isolated customer, technician, category, and address fixtures created');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99410000-0000-4000-8000-000000000001', true);

SELECT lives_ok($$SELECT public.create_customer_address(
  'New','Coordinate Customer','0800000401','4 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10404',NULL,
  13.7563,100.5018)$$,
  'customer creates an address with coordinates');
SELECT ok(EXISTS (SELECT 1 FROM public.addresses
  WHERE user_id='99410000-0000-4000-8000-000000000001'
    AND label='New' AND latitude=13.7563 AND longitude=100.5018),
  'new address stores the database-validated coordinate pair');
SELECT ok((SELECT pg_catalog.count(*) = 1 FROM public.addresses
  WHERE user_id='99410000-0000-4000-8000-000000000001' AND is_default)
  AND EXISTS (SELECT 1 FROM public.addresses
    WHERE user_id='99410000-0000-4000-8000-000000000001'
      AND label='New' AND NOT is_default),
  'create preserves the existing default and does not make the new address default');

SELECT throws_ok($$SELECT public.create_customer_address(
  'Bad','Coordinate Customer','0800000401','5 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10405',NULL,
  NULL,100.5)$$,
  '22023', NULL, 'create rejects NULL latitude');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Bad','Coordinate Customer','0800000401','5 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10405',NULL,
  13.7,NULL)$$,
  '22023', NULL, 'create rejects NULL longitude');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Bad','Coordinate Customer','0800000401','5 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10405',NULL,
  NULL,100.5)$$,
  '22023', NULL, 'create rejects a half-populated coordinate pair');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Bad','Coordinate Customer','0800000401','5 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10405',NULL,
  90.0001,100.5)$$,
  '22023', NULL, 'create rejects latitude outside its range');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Bad','Coordinate Customer','0800000401','5 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10405',NULL,
  13.7,180.0001)$$,
  '22023', NULL, 'create rejects longitude outside its range');

SELECT throws_ok($$SELECT public.create_customer_address(
  'Old Client','Coordinate Customer','0800000401','6 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10406',NULL)$$,
  '22023', NULL, 'legacy nine-argument create returns the migration error');
SELECT is((SELECT pg_catalog.count(*)::integer FROM public.addresses
  WHERE user_id='99410000-0000-4000-8000-000000000001'), 3,
  'legacy create wrapper does not insert an address');

SELECT lives_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000001'::uuid,
  'Primary Updated','Coordinate Customer','0800000401','1 Updated Coordinate Road',
  'Updated Subdistrict','Updated District','Updated Province','10411',
  'updated details',14.25,101.25)$$,
  'customer updates an owned address');
SELECT ok(EXISTS (SELECT 1 FROM public.addresses
  WHERE id='99430000-0000-4000-8000-000000000001'
    AND label='Primary Updated' AND address_line='1 Updated Coordinate Road'
    AND latitude=14.25 AND longitude=101.25 AND is_default),
  'update stores fields and coordinates without changing the default flag');
SELECT ok((SELECT updated_at > '2000-01-01 00:00:00+00'::timestamptz
  FROM public.addresses WHERE id='99430000-0000-4000-8000-000000000001'),
  'address updated_at trigger remains active');
SELECT throws_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000003'::uuid,
  'Hijack','Coordinate Customer','0800000401','3 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10403',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'customer cannot update another customer address');
SELECT throws_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000099'::uuid,
  'Missing','Coordinate Customer','0800000401','9 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10409',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'update hides nonexistent address identity');
SELECT throws_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000001'::uuid,
  'Bad','Coordinate Customer','0800000401','1 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10401',NULL,
  13.7,NULL)$$,
  '22023', NULL, 'update rejects NULL coordinates');
SELECT throws_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000001'::uuid,
  'Bad','Coordinate Customer','0800000401','1 Coordinate Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10401',NULL,
  13.7,-180.0001)$$,
  '22023', NULL, 'update rejects out-of-range coordinates');

SELECT throws_ok($$SELECT public.create_booking(
  '99410000-0000-4000-8000-000000000003'::uuid,
  '99420000-0000-4000-8000-000000000001'::uuid,
  '99430000-0000-4000-8000-000000000002'::uuid,
  pg_catalog.now()+interval '1 day','legacy address without coordinates')$$,
  '22023', NULL, 'booking rejects a legacy address without coordinates');
SELECT lives_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000002'::uuid,
  'Legacy Geocoded','Coordinate Customer','0800000401','2 Geocoded Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10402',NULL,
  15.25,102.25)$$,
  'customer can add coordinates to a legacy address');
SELECT ok(EXISTS (SELECT 1 FROM public.addresses
  WHERE id='99430000-0000-4000-8000-000000000002'
    AND latitude=15.25 AND longitude=102.25 AND NOT is_default),
  'legacy address is geocoded without changing its default flag');

SELECT lives_ok($$SELECT public.create_booking(
  '99410000-0000-4000-8000-000000000003'::uuid,
  '99420000-0000-4000-8000-000000000001'::uuid,
  '99430000-0000-4000-8000-000000000001'::uuid,
  pg_catalog.now()+interval '1 day','phase2 snapshot primary')$$,
  'booking creation succeeds with a coordinate-bearing owned address');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.bookings
  WHERE customer_profile_id='99410000-0000-4000-8000-000000000001'
    AND problem_description='phase2 snapshot primary'
    AND address_latitude_snapshot=14.25 AND address_longitude_snapshot=101.25),
  'booking snapshots coordinates from its address in the database');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.create_booking(
  '99410000-0000-4000-8000-000000000003'::uuid,
  '99420000-0000-4000-8000-000000000001'::uuid,
  '99430000-0000-4000-8000-000000000002'::uuid,
  pg_catalog.now()+interval '2 days','phase2 snapshot legacy geocoded')$$,
  'booking creation succeeds after a legacy address receives coordinates');

SELECT lives_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000001'::uuid,
  'Primary Repositioned','Coordinate Customer','0800000401','1 Repositioned Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10401',NULL,
  16.5,103.5)$$,
  'address coordinates can change after booking creation');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.bookings
  WHERE customer_profile_id='99410000-0000-4000-8000-000000000001'
    AND problem_description='phase2 snapshot primary'
    AND address_latitude_snapshot=14.25 AND address_longitude_snapshot=101.25)
  AND EXISTS (SELECT 1 FROM public.bookings
    WHERE customer_profile_id='99410000-0000-4000-8000-000000000001'
      AND problem_description='phase2 snapshot legacy geocoded'
      AND address_latitude_snapshot=15.25 AND address_longitude_snapshot=102.25),
  'existing booking snapshots do not follow later address updates');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.delete_customer_address(
  '99430000-0000-4000-8000-000000000001'::uuid)$$,
  'customer can delete the address after booking');
RESET ROLE;
SELECT ok(EXISTS (SELECT 1 FROM public.bookings
  WHERE customer_profile_id='99410000-0000-4000-8000-000000000001'
    AND problem_description='phase2 snapshot primary'
    AND address_id IS NULL AND address_latitude_snapshot=14.25
    AND address_longitude_snapshot=101.25),
  'address deletion nulls its FK but preserves the immutable location snapshot');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99410000-0000-4000-8000-000000000003', true);
SELECT throws_ok($$SELECT public.create_customer_address(
  'Tech','Coordinate Technician','0800000403','8 Technician Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10408',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'technician cannot create a customer address');
SELECT throws_ok($$SELECT public.update_customer_address(
  '99430000-0000-4000-8000-000000000003'::uuid,
  'Tech','Coordinate Technician','0800000403','3 Technician Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10403',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'technician cannot update an address as a customer');

RESET ROLE;
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.create_customer_address(
  'Anon','Anonymous','0800000000','0 Anonymous Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10400',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'anonymous role has no execute permission on coordinate create');
RESET ROLE;

SELECT ok((SELECT pg_catalog.count(*) = 6 FROM pg_catalog.pg_proc p
  JOIN pg_catalog.pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.oid IN (
    'public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)'::regprocedure,
    'public.create_customer_address(text,text,text,text,text,text,text,text,text)'::regprocedure,
    'public.update_customer_address(uuid,text,text,text,text,text,text,text,text,text,double precision,double precision)'::regprocedure,
    'public.set_default_address(uuid)'::regprocedure,
    'public.delete_customer_address(uuid)'::regprocedure,
    'public.create_booking(uuid,uuid,uuid,timestamp with time zone,text)'::regprocedure)
    AND pg_catalog.pg_get_userbyid(p.proowner)='postgres'
    AND p.prosecdef
    AND p.proconfig @> ARRAY['search_path=""']
    AND pg_catalog.has_function_privilege('authenticated',p.oid,'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('anon',p.oid,'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('service_role',p.oid,'EXECUTE')),
  'all address and booking RPC signatures have the pinned owner, security, search_path, and execute grants');
SELECT ok(NOT pg_catalog.has_column_privilege(
  'authenticated','public.addresses','latitude','UPDATE'),
  'authenticated cannot directly update addresses.latitude');
SELECT ok(NOT pg_catalog.has_column_privilege(
  'authenticated','public.addresses','longitude','UPDATE'),
  'authenticated cannot directly update addresses.longitude');
SELECT ok('public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)'::regprocedure IS NOT NULL
  AND pg_catalog.pg_get_function_result('public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)'::regprocedure)='void'
  AND 'public.create_customer_address(text,text,text,text,text,text,text,text,text)'::regprocedure IS NOT NULL
  AND pg_catalog.pg_get_function_result('public.create_customer_address(text,text,text,text,text,text,text,text,text)'::regprocedure)='void'
  AND pg_catalog.pg_get_function_result('public.update_customer_address(uuid,text,text,text,text,text,text,text,text,text,double precision,double precision)'::regprocedure)='void'
  AND pg_catalog.pg_get_function_result('public.create_booking(uuid,uuid,uuid,timestamp with time zone,text)'::regprocedure)='uuid',
  'create, update, legacy wrapper, and booking return contracts remain compatible');

SELECT * FROM finish();
ROLLBACK;
