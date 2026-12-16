-- Guarded cleanup for only the synthetic Address Default V2 fixtures.
-- All identity, ownership, final-state and relationship checks run before the
-- first DELETE. Stop if any fixture differs from the expected completed run.
BEGIN;

DO $cleanup_preflight$
DECLARE
  v_customer constant uuid := '99100000-0000-4000-8000-000000000001';
  v_outsider constant uuid := '99100000-0000-4000-8000-000000000002';
BEGIN
  IF EXISTS (SELECT 1 FROM public.technician_profiles
       WHERE profile_id IN (v_customer, v_outsider)) THEN
    RAISE EXCEPTION
      'Cleanup stopped: technician profile exists for a fixture profile';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM auth.users
       WHERE id = v_customer AND email = 'address-default-v2-customer@example.invalid')
     OR NOT EXISTS (SELECT 1 FROM auth.users
       WHERE id = v_outsider AND email = 'address-default-v2-outsider@example.invalid')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
       WHERE id = v_customer AND role = 'customer'
         AND full_name = 'Address Default V2 Customer')
     OR NOT EXISTS (SELECT 1 FROM public.profiles
       WHERE id = v_outsider AND role = 'customer'
         AND full_name = 'Address Default V2 Outsider')
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE user_id = v_customer) <> 2
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE user_id = v_outsider) <> 1
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE id IN (
         '99100000-0000-4000-8000-000000000101'::uuid,
         '99100000-0000-4000-8000-000000000102'::uuid,
         '99100000-0000-4000-8000-000000000103'::uuid)) <> 3
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000101'
         AND user_id = v_customer AND label = 'Concurrency A'
         AND recipient_name = 'Address Default V2 Customer'
         AND phone = '0800000201' AND address_line = '101 Fixture Road'
         AND subdistrict = 'Fixture Subdistrict'
         AND district = 'Fixture District' AND province = 'Fixture Province'
         AND postal_code = '10201'
         AND NOT is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000102'
         AND user_id = v_customer AND label = 'Concurrency B'
         AND recipient_name = 'Address Default V2 Customer'
         AND phone = '0800000201' AND address_line = '102 Fixture Road'
         AND subdistrict = 'Fixture Subdistrict'
         AND district = 'Fixture District' AND province = 'Fixture Province'
         AND postal_code = '10202'
         AND is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000103'
         AND user_id = v_outsider AND label = 'Outsider Control'
         AND recipient_name = 'Address Default V2 Outsider'
         AND phone = '0800000202' AND address_line = '103 Fixture Road'
         AND subdistrict = 'Fixture Subdistrict'
         AND district = 'Fixture District' AND province = 'Fixture Province'
         AND postal_code = '10203'
         AND is_default)
     OR (SELECT pg_catalog.count(*) FROM public.addresses
       WHERE user_id = v_customer AND is_default) <> 1
     OR EXISTS (SELECT 1 FROM public.bookings
       WHERE customer_profile_id IN (v_customer, v_outsider)
          OR technician_profile_id IN (v_customer, v_outsider)) THEN
    RAISE EXCEPTION 'Cleanup stopped: fixture identity, ownership, final state or relationships differ';
  END IF;

  -- Exact fixture IDs and ownership predicates only; no broad table cleanup.
  DELETE FROM public.addresses
  WHERE (id = '99100000-0000-4000-8000-000000000101'::uuid AND user_id = v_customer)
     OR (id = '99100000-0000-4000-8000-000000000102'::uuid AND user_id = v_customer)
     OR (id = '99100000-0000-4000-8000-000000000103'::uuid AND user_id = v_outsider);

  DELETE FROM auth.users
  WHERE (id = v_customer AND email = 'address-default-v2-customer@example.invalid')
     OR (id = v_outsider AND email = 'address-default-v2-outsider@example.invalid');
END;
$cleanup_preflight$;

COMMIT;
