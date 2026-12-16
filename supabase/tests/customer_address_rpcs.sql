-- Customer Address RPC regression suite. Run only on an approved disposable
-- Local database. Fixture writes are enclosed in this transaction and rolled
-- back; this file has not been executed as part of authoring.
BEGIN;
SELECT plan(47);

DO $fixture$
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id IN (
       '98100000-0000-4000-8000-000000000001'::uuid,
       '98100000-0000-4000-8000-000000000002'::uuid,
       '98100000-0000-4000-8000-000000000003'::uuid,
       '98100000-0000-4000-8000-000000000004'::uuid))
     OR EXISTS (SELECT 1 FROM auth.users WHERE email LIKE 'address-rpc-v2-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.service_categories
       WHERE id = '98200000-0000-4000-8000-000000000001'::uuid
          OR slug = 'address-rpc-fixture-v2'
          OR name = 'Address RPC Fixture V2')
     OR EXISTS (SELECT 1 FROM public.addresses WHERE id IN (
       '98300000-0000-4000-8000-000000000001'::uuid,
       '98300000-0000-4000-8000-000000000002'::uuid,
       '98300000-0000-4000-8000-000000000004'::uuid,
       '98300000-0000-4000-8000-000000000003'::uuid,
       '98300000-0000-4000-8000-000000000005'::uuid,
       '98300000-0000-4000-8000-000000000006'::uuid,
       '98300000-0000-4000-8000-000000000007'::uuid))
     OR EXISTS (SELECT 1 FROM public.bookings
       WHERE id = '98400000-0000-4000-8000-000000000001'::uuid) THEN
    RAISE EXCEPTION 'Address RPC fixture collision; no fixture rows were changed';
  END IF;

  INSERT INTO auth.users (id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
  VALUES
    ('98100000-0000-4000-8000-000000000001','authenticated','authenticated',
     'address-rpc-v2-customer@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Address RPC Customer","role":"customer","phone":"0800000101"}'),
    ('98100000-0000-4000-8000-000000000002','authenticated','authenticated',
     'address-rpc-v2-outsider@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Address RPC Outsider","role":"customer","phone":"0800000102"}'),
    ('98100000-0000-4000-8000-000000000003','authenticated','authenticated',
     'address-rpc-v2-technician@example.invalid','',pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Address RPC Technician","role":"technician","phone":"0800000103"}');

  INSERT INTO public.service_categories (id, name, slug, is_active)
  VALUES ('98200000-0000-4000-8000-000000000001',
          'Address RPC Fixture V2', 'address-rpc-fixture-v2', true);
  INSERT INTO public.addresses
    (id,user_id,label,recipient_name,phone,address_line,subdistrict,
     district,province,postal_code,is_default)
  VALUES
    ('98300000-0000-4000-8000-000000000001',
     '98100000-0000-4000-8000-000000000002','Outsider Address',
     'Address RPC Outsider','0800000102','2 Fixture Road','Fixture Subdistrict',
     'Fixture District','Fixture Province','10102',true),
    ('98300000-0000-4000-8000-000000000002',
     '98100000-0000-4000-8000-000000000001','Default Candidate',
     'Address RPC Customer','0800000101','6 Fixture Road','Fixture Subdistrict',
     'Fixture District','Fixture Province','10106',true),
    ('98300000-0000-4000-8000-000000000004',
     '98100000-0000-4000-8000-000000000001','Next Default',
     'Address RPC Customer','0800000101','7 Fixture Road','Fixture Subdistrict',
     'Fixture District','Fixture Province','10107',false),
    ('98300000-0000-4000-8000-000000000005',
     '98100000-0000-4000-8000-000000000003','Technician Address',
     'Address RPC Technician','0800000103','8 Fixture Road','Fixture Subdistrict',
     'Fixture District','Fixture Province','10108',false);

  IF NOT EXISTS (SELECT 1 FROM public.profiles
      WHERE id='98100000-0000-4000-8000-000000000001' AND role='customer')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
      WHERE id='98100000-0000-4000-8000-000000000002' AND role='customer')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
      WHERE id='98100000-0000-4000-8000-000000000003' AND role='technician')
     OR NOT EXISTS (SELECT 1 FROM public.technician_profiles
      WHERE profile_id='98100000-0000-4000-8000-000000000003')
     OR NOT EXISTS (SELECT 1 FROM public.addresses
      WHERE id='98300000-0000-4000-8000-000000000005'
        AND user_id='98100000-0000-4000-8000-000000000003'
        AND label='Technician Address' AND NOT is_default) THEN
    RAISE EXCEPTION 'Auth trigger did not create expected customer profiles';
  END IF;
END;
$fixture$;
SELECT pass('synthetic customer fixtures created with collision guard');

SELECT ok(EXISTS (
  SELECT 1 FROM public.addresses
  WHERE id='98300000-0000-4000-8000-000000000002'::uuid
    AND latitude IS NULL AND longitude IS NULL
), 'legacy address accepts a NULL coordinate pair');
SELECT lives_ok($$UPDATE public.addresses
  SET latitude=13.7563, longitude=100.5018
  WHERE id='98300000-0000-4000-8000-000000000004'::uuid$$,
  'address accepts an in-range coordinate pair');
SELECT ok(EXISTS (
  SELECT 1 FROM public.addresses
  WHERE id='98300000-0000-4000-8000-000000000004'::uuid
    AND latitude=13.7563 AND longitude=100.5018
), 'valid address coordinates are stored without changing their values');
SELECT throws_ok($$UPDATE public.addresses
  SET latitude=13.7, longitude=NULL
  WHERE id='98300000-0000-4000-8000-000000000004'::uuid$$,
  '23514', NULL, 'address rejects a half-populated coordinate pair');
SELECT throws_ok($$UPDATE public.addresses
  SET latitude=90.0001, longitude=100.5018
  WHERE id='98300000-0000-4000-8000-000000000004'::uuid$$,
  '23514', NULL, 'address rejects latitude outside the geographic range');
SELECT throws_ok($$UPDATE public.addresses
  SET latitude=13.7563, longitude=180.0001
  WHERE id='98300000-0000-4000-8000-000000000004'::uuid$$,
  '23514', NULL, 'address rejects longitude outside the geographic range');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98100000-0000-4000-8000-000000000001',true);

SELECT lives_ok($$SELECT public.create_customer_address(
  'Home','Fixture Customer','0800000101','1 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10101',NULL,
  13.7563,100.5018)$$,
  'customer creates an address');
SELECT is((SELECT pg_catalog.count(*)::integer FROM public.addresses
  WHERE user_id=auth.uid() AND label='Home'),1,
  'created address is owned by the authenticated customer');

SELECT lives_ok($$SELECT public.create_customer_address(
  'Office','Fixture Customer','0800000101','3 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10103','Suite 2',
  13.7650,100.5120)$$,
  'customer creates a second address');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Legacy Client','Fixture Customer','0800000101','10 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10110',NULL)$$,
  '22023', NULL, 'legacy nine-argument create requires a client update');
SELECT is((SELECT pg_catalog.count(*)::integer FROM public.addresses
  WHERE user_id='98100000-0000-4000-8000-000000000001'::uuid),4,
  'legacy create wrapper does not insert an address');
SELECT lives_ok($$SELECT public.set_default_address(
  '98300000-0000-4000-8000-000000000004'::uuid)$$,
  'customer sets an owned address as default');
SELECT is((SELECT pg_catalog.count(*)::integer FROM public.addresses
  WHERE user_id=auth.uid() AND is_default),1,
  'there is only one default address for this user');
SELECT ok(
  EXISTS (SELECT 1 FROM public.addresses
    WHERE id='98300000-0000-4000-8000-000000000002'::uuid AND NOT is_default)
  AND EXISTS (SELECT 1 FROM public.addresses
    WHERE id='98300000-0000-4000-8000-000000000004'::uuid AND is_default),
  'setting a new default clears the previous address and selects the new one');

SELECT throws_ok($$SELECT public.set_default_address(NULL::uuid)$$,
  '22023', NULL, 'set_default_address rejects a NULL address ID');
SELECT throws_ok($$SELECT public.delete_customer_address(NULL::uuid)$$,
  '22023', NULL, 'delete_customer_address rejects a NULL address ID');
SELECT throws_ok($$SELECT public.set_default_address(
  '98300000-0000-4000-8000-000000000006'::uuid)$$,
  '42501', NULL, 'set_default_address rejects a missing address ID');
SELECT throws_ok($$SELECT public.delete_customer_address(
  '98300000-0000-4000-8000-000000000007'::uuid)$$,
  '42501', NULL, 'delete_customer_address rejects a missing address ID');

SELECT throws_ok($$SELECT public.set_default_address(
  '98300000-0000-4000-8000-000000000001'::uuid)$$,
  '42501', NULL, 'customer cannot set another user address as default');
SELECT throws_ok($$SELECT public.delete_customer_address(
  '98300000-0000-4000-8000-000000000001'::uuid)$$,
  '42501', NULL, 'customer cannot delete another user address');
SELECT throws_ok($$SELECT public.create_customer_address(
  '', 'Fixture Customer','0800000101','1 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10101',NULL,
  13.7,100.5)$$,
  '22023', NULL, 'invalid address input is rejected');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Invalid postal','Fixture Customer','0800000101','1 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','1010A',NULL,
  13.7,100.5)$$,
  '22023', NULL, 'non-five-digit postal code is rejected');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Invalid detail','Fixture Customer','0800000101','1 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10101',
  pg_catalog.repeat('x',501),13.7,100.5)$$,
  '22023', NULL, 'additional details longer than the table limit are rejected');
SELECT throws_ok($$SELECT public.create_customer_address(
  'Missing phone','Fixture Customer',NULL,'1 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10101',NULL,
  13.7,100.5)$$,
  '22023', NULL, 'missing required address input is rejected');
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98100000-0000-4000-8000-000000000003',true);
SELECT throws_ok($$SELECT public.create_customer_address(
  'Technician','Address RPC Technician','0800000103','8 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10108',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'technician cannot create a customer address');
SELECT throws_ok($$SELECT public.set_default_address(
  '98300000-0000-4000-8000-000000000005'::uuid)$$,
  '42501', NULL, 'technician cannot set default on own address');
SELECT throws_ok($$SELECT public.delete_customer_address(
  '98300000-0000-4000-8000-000000000005'::uuid)$$,
  '42501', NULL, 'technician cannot delete own address');
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98100000-0000-4000-8000-000000000004',true);
SELECT throws_ok($$SELECT public.create_customer_address(
  'Missing profile','No Profile','0800000104','9 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10109',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'caller without a profile cannot create a customer address');
SELECT throws_ok($$SELECT public.set_default_address(
  '98300000-0000-4000-8000-000000000002'::uuid)$$,
  '42501', NULL, 'caller without a profile cannot set a default address');
SELECT throws_ok($$SELECT public.delete_customer_address(
  '98300000-0000-4000-8000-000000000002'::uuid)$$,
  '42501', NULL, 'caller without a profile cannot delete an address');
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98100000-0000-4000-8000-000000000001',true);

SELECT ok(
  NOT pg_catalog.has_table_privilege('authenticated','public.addresses','INSERT')
  AND NOT pg_catalog.has_table_privilege('authenticated','public.addresses','UPDATE')
  AND NOT pg_catalog.has_table_privilege('authenticated','public.addresses','DELETE')
  AND pg_catalog.has_function_privilege('authenticated',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text)','EXECUTE')
  AND pg_catalog.has_function_privilege('authenticated',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)','EXECUTE')
  AND pg_catalog.has_function_privilege('authenticated',
    'public.set_default_address(uuid)','EXECUTE')
  AND pg_catalog.has_function_privilege('authenticated',
    'public.delete_customer_address(uuid)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('anon',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('anon',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('anon',
    'public.set_default_address(uuid)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('anon',
    'public.delete_customer_address(uuid)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('service_role',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('service_role',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('service_role',
    'public.set_default_address(uuid)','EXECUTE')
  AND NOT pg_catalog.has_function_privilege('service_role',
    'public.delete_customer_address(uuid)','EXECUTE'),
  'effective RPC execute is authenticated-only and direct address writes remain denied');
SELECT throws_ok($$UPDATE public.addresses SET label='Hijacked'
  WHERE id='98300000-0000-4000-8000-000000000001'::uuid$$,
  '42501', NULL, 'customer cannot directly edit another user address');

SET LOCAL ROLE anon;
SELECT pg_catalog.set_config('request.jwt.claim.sub','',true);
SELECT throws_ok($$SELECT public.create_customer_address(
  'Home','Unauthenticated','0800000103','4 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10104',NULL,
  13.7,100.5)$$,
  '42501', NULL, 'unauthenticated caller cannot execute the address RPC');
SELECT throws_ok($$SELECT public.set_default_address(
  '98300000-0000-4000-8000-000000000004'::uuid)$$,
  '42501', NULL, 'unauthenticated caller cannot execute set_default_address');
SELECT throws_ok($$SELECT public.delete_customer_address(
  '98300000-0000-4000-8000-000000000004'::uuid)$$,
  '42501', NULL, 'unauthenticated caller cannot execute delete_customer_address');
RESET ROLE;

-- Add an address-backed booking as the migration owner, then exercise the
-- customer delete RPC. FK ON DELETE SET NULL must leave booking snapshots intact.
INSERT INTO public.addresses
  (id,user_id,label,recipient_name,phone,address_line,subdistrict,
   district,province,postal_code,is_default)
VALUES ('98300000-0000-4000-8000-000000000003',
  '98100000-0000-4000-8000-000000000001','Booking Home',
  'Fixture Customer','0800000101','5 Fixture Road','Fixture Subdistrict',
  'Fixture District','Fixture Province','10105',false);
INSERT INTO public.bookings (
  id,customer_profile_id,technician_profile_id,service_category_id,address_id,
  address_label_snapshot,address_recipient_name_snapshot,address_phone_snapshot,
  address_line_snapshot,address_subdistrict_snapshot,address_district_snapshot,
  address_province_snapshot,address_postal_code_snapshot,scheduled_at,
  problem_description
)
VALUES (
  '98400000-0000-4000-8000-000000000001',
  '98100000-0000-4000-8000-000000000001',
  '98100000-0000-4000-8000-000000000003',
  '98200000-0000-4000-8000-000000000001',
  '98300000-0000-4000-8000-000000000003',
  'Booking Home','Fixture Customer','0800000101','5 Fixture Road',
  'Fixture Subdistrict','Fixture District','Fixture Province','10105',
  pg_catalog.now()+interval '1 day','Synthetic address snapshot fixture'
);

SELECT ok(EXISTS (
  SELECT 1 FROM public.bookings
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid
    AND address_latitude_snapshot IS NULL
    AND address_longitude_snapshot IS NULL
), 'legacy booking accepts a NULL location snapshot pair');
SELECT lives_ok($$UPDATE public.bookings
  SET address_latitude_snapshot=13.7563,
      address_longitude_snapshot=100.5018
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid$$,
  'booking accepts an in-range location snapshot pair');
SELECT ok(EXISTS (
  SELECT 1 FROM public.bookings
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid
    AND address_latitude_snapshot=13.7563
    AND address_longitude_snapshot=100.5018
), 'valid booking location snapshots are stored without changing their values');
SELECT throws_ok($$UPDATE public.bookings
  SET address_latitude_snapshot=13.7,
      address_longitude_snapshot=NULL
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid$$,
  '23514', NULL, 'booking rejects a half-populated location snapshot pair');
SELECT throws_ok($$UPDATE public.bookings
  SET address_latitude_snapshot=90.0001,
      address_longitude_snapshot=100.5018
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid$$,
  '23514', NULL, 'booking rejects snapshot latitude outside the geographic range');
SELECT throws_ok($$UPDATE public.bookings
  SET address_latitude_snapshot=13.7563,
      address_longitude_snapshot=180.0001
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid$$,
  '23514', NULL, 'booking rejects snapshot longitude outside the geographic range');
SELECT throws_ok($$UPDATE public.bookings
  SET customer_profile_id=NULL,
      address_id=NULL,
      problem_description=NULL,
      address_label_snapshot=NULL,
      address_recipient_name_snapshot=NULL,
      address_phone_snapshot=NULL,
      address_line_snapshot=NULL,
      address_subdistrict_snapshot=NULL,
      address_district_snapshot=NULL,
      address_province_snapshot=NULL,
      address_postal_code_snapshot=NULL,
      address_additional_details_snapshot=NULL,
      pii_redacted_at=pg_catalog.now()
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid$$,
  '23514', NULL, 'redacted booking cannot retain location snapshots');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','98100000-0000-4000-8000-000000000001',true);
SELECT lives_ok($$SELECT public.delete_customer_address(
  '98300000-0000-4000-8000-000000000003'::uuid)$$,
  'customer deletes an owned address referenced by a booking');
RESET ROLE;
SELECT ok(EXISTS (
  SELECT 1 FROM public.bookings b
  WHERE b.id='98400000-0000-4000-8000-000000000001'
    AND b.address_id IS NULL
    AND b.address_label_snapshot='Booking Home'
    AND b.address_phone_snapshot='0800000101'
    AND b.address_latitude_snapshot=13.7563
    AND b.address_longitude_snapshot=100.5018
    AND b.problem_description='Synthetic address snapshot fixture'
    AND b.pii_redacted_at IS NULL
), 'address FK sets address_id NULL and preserves text and location snapshots');

DELETE FROM auth.users
WHERE id='98100000-0000-4000-8000-000000000001'::uuid;
SELECT ok(EXISTS (
  SELECT 1 FROM public.bookings
  WHERE id='98400000-0000-4000-8000-000000000001'::uuid
    AND pii_redacted_at IS NOT NULL
    AND address_id IS NULL
    AND address_label_snapshot IS NULL
    AND address_latitude_snapshot IS NULL
    AND address_longitude_snapshot IS NULL
), 'account erasure clears the location snapshot with the text snapshots');

SELECT ok(position('FOR UPDATE' IN pg_catalog.pg_get_functiondef(
  'public.set_default_address(uuid)'::regprocedure)) > 0,
  'default-address RPC includes the per-profile serialization lock');

SELECT * FROM finish();
ROLLBACK;
