-- Idempotent cleanup for any completed or partial Phase 2 concurrency run.
-- Run only on the approved Local database after both sessions have stopped.
BEGIN;

DO $cleanup_preflight$
BEGIN
  -- Serialize repeated cleanup invocations; this lock is scoped to this fixture.
  PERFORM pg_catalog.pg_advisory_xact_lock(99514000, 1);

  -- Reject a reused fixture ID, email namespace, or natural key before deleting.
  IF EXISTS (SELECT 1 FROM auth.users u
       WHERE (u.id='99510000-0000-4000-8000-000000000001'::uuid
          AND (u.aud IS DISTINCT FROM 'authenticated'
            OR u.role IS DISTINCT FROM 'authenticated'
            OR u.email IS DISTINCT FROM 'address-booking-v1-customer@example.invalid'
            OR u.raw_user_meta_data->>'role' IS DISTINCT FROM 'customer'
            OR u.raw_user_meta_data->>'full_name' IS DISTINCT FROM 'Concurrency Customer'
            OR u.raw_user_meta_data->>'phone' IS DISTINCT FROM '0800000501'))
          OR (u.id='99510000-0000-4000-8000-000000000002'::uuid
          AND (u.aud IS DISTINCT FROM 'authenticated'
            OR u.role IS DISTINCT FROM 'authenticated'
            OR u.email IS DISTINCT FROM 'address-booking-v1-technician@example.invalid'
            OR u.raw_user_meta_data->>'role' IS DISTINCT FROM 'technician'
            OR u.raw_user_meta_data->>'full_name' IS DISTINCT FROM 'Concurrency Technician'
            OR u.raw_user_meta_data->>'phone' IS DISTINCT FROM '0800000502')))
     OR EXISTS (SELECT 1 FROM auth.users u
       WHERE u.email LIKE 'address-booking-v1-%@example.invalid'
         AND u.id NOT IN (
           '99510000-0000-4000-8000-000000000001'::uuid,
           '99510000-0000-4000-8000-000000000002'::uuid)) THEN
    RAISE EXCEPTION 'Cleanup aborted: Auth fixture identity does not match Phase 2 fixture';
  END IF;

  IF EXISTS (SELECT 1 FROM public.profiles p
       WHERE (p.id='99510000-0000-4000-8000-000000000001'::uuid
          AND (p.email IS DISTINCT FROM 'address-booking-v1-customer@example.invalid'
            OR p.role IS DISTINCT FROM 'customer'
            OR p.full_name IS DISTINCT FROM 'Concurrency Customer'
            OR p.phone IS DISTINCT FROM '0800000501'))
          OR (p.id='99510000-0000-4000-8000-000000000002'::uuid
          AND (p.email IS DISTINCT FROM 'address-booking-v1-technician@example.invalid'
            OR p.role IS DISTINCT FROM 'technician'
            OR p.full_name IS DISTINCT FROM 'Concurrency Technician'
            OR p.phone IS DISTINCT FROM '0800000502')))
     OR EXISTS (SELECT 1 FROM public.technician_profiles tp
       WHERE tp.profile_id='99510000-0000-4000-8000-000000000002'::uuid
         AND tp.status IS DISTINCT FROM 'approved') THEN
    RAISE EXCEPTION 'Cleanup aborted: Profile or Technician identity does not match fixture';
  END IF;

  IF EXISTS (SELECT 1 FROM public.service_categories c
       WHERE c.id='99520000-0000-4000-8000-000000000001'::uuid
         AND (c.name IS DISTINCT FROM 'Address Booking Concurrency Fixture'
           OR c.slug IS DISTINCT FROM 'address-booking-v1-fixture'
           OR c.is_active IS DISTINCT FROM true))
     OR EXISTS (SELECT 1 FROM public.service_categories c
       WHERE (c.name='Address Booking Concurrency Fixture'
           OR c.slug='address-booking-v1-fixture')
         AND c.id<>'99520000-0000-4000-8000-000000000001'::uuid) THEN
    RAISE EXCEPTION 'Cleanup aborted: Category identity does not match fixture';
  END IF;

  IF EXISTS (SELECT 1 FROM public.addresses a
       WHERE a.id='99530000-0000-4000-8000-000000000001'::uuid
         AND (a.user_id IS DISTINCT FROM '99510000-0000-4000-8000-000000000001'::uuid
           OR a.recipient_name IS DISTINCT FROM 'Concurrency Customer'
           OR a.phone IS DISTINCT FROM '0800000501'
           OR a.subdistrict IS DISTINCT FROM 'Fixture Subdistrict'
           OR a.district IS DISTINCT FROM 'Fixture District'
           OR a.province IS DISTINCT FROM 'Fixture Province'
           OR a.postal_code IS DISTINCT FROM '10501'
           OR a.additional_details IS NOT NULL
           OR a.is_default IS DISTINCT FROM true
           OR NOT COALESCE((
             (a.label='Concurrency Home'
               AND a.address_line='1 Concurrency Road'
               AND a.latitude=13.7563 AND a.longitude=100.5018)
             OR (a.label='Concurrency Updated'
               AND a.address_line='1 Updated Concurrency Road'
               AND a.latitude=14.25 AND a.longitude=101.25)
             OR (a.label='Concurrency Final'
               AND a.address_line='1 Final Concurrency Road'
                AND a.latitude=15.5 AND a.longitude=102.5)), false)))
     OR EXISTS (SELECT 1 FROM public.addresses a
       WHERE a.user_id='99510000-0000-4000-8000-000000000001'::uuid
         AND a.id<>'99530000-0000-4000-8000-000000000001'::uuid) THEN
    RAISE EXCEPTION 'Cleanup aborted: Address identity or known test state does not match fixture';
  END IF;

  IF EXISTS (SELECT 1 FROM public.technician_service_categories link
       WHERE (link.technician_profile_id='99510000-0000-4000-8000-000000000002'::uuid
          AND link.category_id<>'99520000-0000-4000-8000-000000000001'::uuid)
          OR (link.category_id='99520000-0000-4000-8000-000000000001'::uuid
          AND link.technician_profile_id<>'99510000-0000-4000-8000-000000000002'::uuid)) THEN
    RAISE EXCEPTION 'Cleanup aborted: unexpected technician/category link references fixture';
  END IF;

  -- Only the two exact problem descriptions and the complete fixture FK tuple
  -- identify bookings created by these two session scripts. Any other booking
  -- linked to a fixture identity is ambiguous and must be preserved.
  IF EXISTS (SELECT 1 FROM public.bookings b
       WHERE b.problem_description IN (
           'phase2-concurrency-a-booking','phase2-concurrency-b-booking')
         AND (b.customer_profile_id IS DISTINCT FROM '99510000-0000-4000-8000-000000000001'::uuid
           OR b.technician_profile_id IS DISTINCT FROM '99510000-0000-4000-8000-000000000002'::uuid
           OR b.service_category_id IS DISTINCT FROM '99520000-0000-4000-8000-000000000001'::uuid
           OR b.address_id IS DISTINCT FROM '99530000-0000-4000-8000-000000000001'::uuid))
     OR EXISTS (SELECT 1 FROM public.bookings b
       WHERE (b.customer_profile_id='99510000-0000-4000-8000-000000000001'::uuid
           OR b.technician_profile_id='99510000-0000-4000-8000-000000000002'::uuid
           OR b.service_category_id='99520000-0000-4000-8000-000000000001'::uuid
           OR b.address_id='99530000-0000-4000-8000-000000000001'::uuid)
         AND b.problem_description IS DISTINCT FROM 'phase2-concurrency-a-booking'
         AND b.problem_description IS DISTINCT FROM 'phase2-concurrency-b-booking') THEN
    RAISE EXCEPTION 'Cleanup aborted: a related Booking cannot be verified as a Phase 2 fixture';
  END IF;
END;
$cleanup_preflight$;

-- Delete dependents before their referenced rows: bookings restrict technician
-- and category deletion, address FKs are SET NULL, and technician links restrict
-- category deletion. Every predicate includes fixture identity fields.
DELETE FROM public.bookings b
WHERE b.customer_profile_id='99510000-0000-4000-8000-000000000001'::uuid
  AND b.technician_profile_id='99510000-0000-4000-8000-000000000002'::uuid
  AND b.service_category_id='99520000-0000-4000-8000-000000000001'::uuid
  AND b.address_id='99530000-0000-4000-8000-000000000001'::uuid
  AND b.problem_description IN (
    'phase2-concurrency-a-booking','phase2-concurrency-b-booking');

DELETE FROM public.addresses a
WHERE a.id='99530000-0000-4000-8000-000000000001'::uuid
  AND a.user_id='99510000-0000-4000-8000-000000000001'::uuid;

DELETE FROM public.technician_service_categories link
WHERE link.technician_profile_id='99510000-0000-4000-8000-000000000002'::uuid
  AND link.category_id='99520000-0000-4000-8000-000000000001'::uuid;

DELETE FROM auth.users u
WHERE (u.id='99510000-0000-4000-8000-000000000001'::uuid
    AND u.email='address-booking-v1-customer@example.invalid')
   OR (u.id='99510000-0000-4000-8000-000000000002'::uuid
    AND u.email='address-booking-v1-technician@example.invalid');

DELETE FROM public.service_categories c
WHERE c.id='99520000-0000-4000-8000-000000000001'::uuid
  AND c.name='Address Booking Concurrency Fixture'
  AND c.slug='address-booking-v1-fixture';

COMMIT;
