-- Guarded cleanup for only the Set/Delete V1 concurrency fixtures.
-- Run after both sessions pass; stop if identity or final state differs.
BEGIN;

DO $cleanup_preflight$
DECLARE
  v_customer constant uuid := '99200000-0000-4000-8000-000000000001';
  v_outsider constant uuid := '99200000-0000-4000-8000-000000000002';
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_stat_activity
       WHERE application_name IN (
         'fixmatch-address-set-delete-v1-a-starting',
         'fixmatch-address-set-delete-v1-a-locked',
         'fixmatch-address-set-delete-v1-b-waiting')
         AND pid <> pg_catalog.pg_backend_pid()) THEN
    RAISE EXCEPTION
      'Cleanup stopped: a set/delete concurrency session is still connected';
  END IF;

  IF EXISTS (SELECT 1 FROM public.technician_profiles
       WHERE profile_id IN (v_customer, v_outsider)) THEN
    RAISE EXCEPTION
      'Cleanup stopped: technician profile exists for a fixture profile';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM auth.users
       WHERE id = v_customer
         AND email = 'address-set-delete-v1-customer@example.invalid')
     OR NOT EXISTS (SELECT 1 FROM auth.users
       WHERE id = v_outsider
         AND email = 'address-set-delete-v1-outsider@example.invalid')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
       WHERE id = v_customer AND role = 'customer')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
       WHERE id = v_outsider AND role = 'customer')
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE user_id = v_customer) <> 1
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE user_id = v_outsider) <> 1
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE id IN (
         '99200000-0000-4000-8000-000000000201'::uuid,
         '99200000-0000-4000-8000-000000000202'::uuid,
         '99200000-0000-4000-8000-000000000203'::uuid)) <> 2
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000201'
         AND user_id = v_customer AND label = 'Set target'
         AND recipient_name = 'Set Delete V1 Customer'
         AND phone = '0800000301' AND address_line = '201 Fixture Road'
         AND subdistrict = 'Fixture Subdistrict'
         AND district = 'Fixture District' AND province = 'Fixture Province'
         AND postal_code = '10301' AND is_default)
     OR EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000202')
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000203'
         AND user_id = v_outsider AND label = 'Outsider control'
         AND recipient_name = 'Set Delete V1 Outsider'
         AND phone = '0800000302' AND address_line = '203 Fixture Road'
         AND subdistrict = 'Fixture Subdistrict'
         AND district = 'Fixture District' AND province = 'Fixture Province'
         AND postal_code = '10303' AND is_default)
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE user_id = v_customer AND is_default) <> 1
     OR EXISTS (SELECT 1 FROM public.bookings
       WHERE customer_profile_id IN (v_customer, v_outsider)
          OR technician_profile_id IN (v_customer, v_outsider)) THEN
    RAISE EXCEPTION
      'Cleanup stopped: fixture identity, ownership, final state or relationships differ';
  END IF;

  DELETE FROM public.addresses
  WHERE (id = '99200000-0000-4000-8000-000000000201'::uuid AND user_id = v_customer)
     OR (id = '99200000-0000-4000-8000-000000000203'::uuid AND user_id = v_outsider);

  DELETE FROM auth.users
  WHERE (id = v_customer
         AND email = 'address-set-delete-v1-customer@example.invalid')
     OR (id = v_outsider
         AND email = 'address-set-delete-v1-outsider@example.invalid');
END;
$cleanup_preflight$;

COMMIT;
