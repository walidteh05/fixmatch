-- Synthetic fixtures for concurrent set_default_address/delete_customer_address.
-- Apply setup only on a disposable database and run Sessions A/B separately.
BEGIN;

DO $preflight$
DECLARE
  v_customer constant uuid := '99200000-0000-4000-8000-000000000001';
  v_outsider constant uuid := '99200000-0000-4000-8000-000000000002';
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id IN (v_customer, v_outsider))
     OR EXISTS (SELECT 1 FROM auth.users
       WHERE email LIKE 'address-set-delete-v1-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.profiles WHERE id IN (v_customer, v_outsider))
     OR EXISTS (SELECT 1 FROM public.technician_profiles
       WHERE profile_id IN (v_customer, v_outsider))
     OR EXISTS (SELECT 1 FROM public.technician_service_categories
       WHERE technician_profile_id IN (v_customer, v_outsider))
     OR EXISTS (SELECT 1 FROM public.bookings
       WHERE customer_profile_id IN (v_customer, v_outsider)
          OR technician_profile_id IN (v_customer, v_outsider))
     OR EXISTS (SELECT 1 FROM public.addresses WHERE id IN (
       '99200000-0000-4000-8000-000000000201'::uuid,
       '99200000-0000-4000-8000-000000000202'::uuid,
       '99200000-0000-4000-8000-000000000203'::uuid)) THEN
    RAISE EXCEPTION 'Set/delete concurrency fixture collision; no rows changed';
  END IF;

  INSERT INTO auth.users (id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
  VALUES
    (v_customer, 'authenticated', 'authenticated',
     'address-set-delete-v1-customer@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Set Delete V1 Customer","role":"customer","phone":"0800000301"}'),
    (v_outsider, 'authenticated', 'authenticated',
     'address-set-delete-v1-outsider@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Set Delete V1 Outsider","role":"customer","phone":"0800000302"}');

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
    ('99200000-0000-4000-8000-000000000201', v_customer,
     'Set target', 'Set Delete V1 Customer', '0800000301',
     '201 Fixture Road', 'Fixture Subdistrict', 'Fixture District',
     'Fixture Province', '10301', true),
    ('99200000-0000-4000-8000-000000000202', v_customer,
     'Delete target', 'Set Delete V1 Customer', '0800000301',
     '202 Fixture Road', 'Fixture Subdistrict', 'Fixture District',
     'Fixture Province', '10302', false),
    ('99200000-0000-4000-8000-000000000203', v_outsider,
     'Outsider control', 'Set Delete V1 Outsider', '0800000302',
     '203 Fixture Road', 'Fixture Subdistrict', 'Fixture District',
     'Fixture Province', '10303', true);

  IF (SELECT pg_catalog.count(*) FROM public.addresses
      WHERE user_id = v_customer AND is_default) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000201'
         AND user_id = v_customer AND is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000202'
         AND user_id = v_customer AND NOT is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000203'
         AND user_id = v_outsider AND is_default) THEN
    RAISE EXCEPTION 'Set/delete concurrency fixtures failed post-insert verification';
  END IF;
END;
$preflight$;

COMMIT;
