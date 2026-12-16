-- Synthetic fixtures for the two-session default-address lock test.
-- Run only against the approved Supabase Local project after reviewing the
-- collision guard. This file has not been executed.
BEGIN;

DO $preflight$
DECLARE
  v_customer constant uuid := '99100000-0000-4000-8000-000000000001';
  v_outsider constant uuid := '99100000-0000-4000-8000-000000000002';
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id IN (v_customer, v_outsider))
     OR EXISTS (SELECT 1 FROM auth.users WHERE email LIKE 'address-default-v2-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.profiles WHERE id IN (v_customer, v_outsider))
     OR EXISTS (SELECT 1 FROM public.addresses WHERE id IN (
       '99100000-0000-4000-8000-000000000101'::uuid,
       '99100000-0000-4000-8000-000000000102'::uuid,
       '99100000-0000-4000-8000-000000000103'::uuid)) THEN
    RAISE EXCEPTION 'Address-default v2 fixture collision; no rows changed';
  END IF;

  INSERT INTO auth.users (id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
  VALUES
    (v_customer, 'authenticated', 'authenticated',
     'address-default-v2-customer@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Address Default V2 Customer","role":"customer","phone":"0800000201"}'),
    (v_outsider, 'authenticated', 'authenticated',
     'address-default-v2-outsider@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Address Default V2 Outsider","role":"customer","phone":"0800000202"}');

  IF NOT EXISTS (SELECT 1 FROM public.profiles
       WHERE id = v_customer AND role = 'customer')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
       WHERE id = v_outsider AND role = 'customer') THEN
    RAISE EXCEPTION 'Auth trigger did not create expected customer profiles';
  END IF;

  INSERT INTO public.addresses
    (id, user_id, label, recipient_name, phone, address_line, subdistrict,
     district, province, postal_code, is_default)
  VALUES
    ('99100000-0000-4000-8000-000000000101', v_customer,
     'Concurrency A', 'Address Default V2 Customer', '0800000201',
     '101 Fixture Road', 'Fixture Subdistrict', 'Fixture District',
     'Fixture Province', '10201', true),
    ('99100000-0000-4000-8000-000000000102', v_customer,
     'Concurrency B', 'Address Default V2 Customer', '0800000201',
     '102 Fixture Road', 'Fixture Subdistrict', 'Fixture District',
     'Fixture Province', '10202', false),
    ('99100000-0000-4000-8000-000000000103', v_outsider,
     'Outsider Control', 'Address Default V2 Outsider', '0800000202',
     '103 Fixture Road', 'Fixture Subdistrict', 'Fixture District',
     'Fixture Province', '10203', true);

  IF (SELECT pg_catalog.count(*) FROM public.addresses
      WHERE user_id = v_customer AND is_default) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000101'
         AND user_id = v_customer AND is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000102'
         AND user_id = v_customer AND NOT is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000103'
         AND user_id = v_outsider AND is_default) THEN
    RAISE EXCEPTION 'Address-default fixtures failed post-insert verification';
  END IF;
END;
$preflight$;

COMMIT;
