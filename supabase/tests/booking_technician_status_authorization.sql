-- Run only against a disposable Local Supabase stack after explicit approval.
-- Fixtures are collision-checked and all test data is rolled back.
BEGIN;
SELECT plan(32);

CREATE TEMP TABLE booking_technician_status_fixtures (
  fixture_name text PRIMARY KEY,
  booking_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  technician_id uuid NOT NULL
) ON COMMIT DROP;
GRANT SELECT ON booking_technician_status_fixtures TO authenticated;

DO $fixture_setup$
DECLARE
  v_customer constant uuid := '76000000-0000-4000-8000-000000000001';
  v_other_customer constant uuid := '76000000-0000-4000-8000-000000000002';
  v_approved constant uuid := '76000000-0000-4000-8000-000000000003';
  v_suspended constant uuid := '76000000-0000-4000-8000-000000000004';
  v_rejected constant uuid := '76000000-0000-4000-8000-000000000005';
  v_pending constant uuid := '76000000-0000-4000-8000-000000000006';
  v_outsider_technician constant uuid := '76000000-0000-4000-8000-000000000007';
  v_category constant uuid := '77000000-0000-4000-8000-000000000001';
  v_customer_address constant uuid := '78000000-0000-4000-8000-000000000001';
  v_other_address constant uuid := '78000000-0000-4000-8000-000000000002';
  v_fixture record;
  v_booking_id uuid;
BEGIN
  IF EXISTS (
    SELECT 1 FROM auth.users
    WHERE id IN (v_customer, v_other_customer, v_approved, v_suspended,
                 v_rejected, v_pending, v_outsider_technician)
       OR email LIKE 'booking-tech-status-v1-%@example.invalid'
  ) OR EXISTS (
    SELECT 1 FROM public.service_categories
    WHERE id = v_category OR slug = 'booking-tech-status-v1'
  ) OR EXISTS (
    SELECT 1 FROM public.addresses
    WHERE id IN (v_customer_address, v_other_address)
  ) THEN
    RAISE EXCEPTION 'Technician-status fixture collision; no rows were changed';
  END IF;

  INSERT INTO auth.users
    (id, aud, role, email, encrypted_password, email_confirmed_at,
     raw_app_meta_data, raw_user_meta_data)
  VALUES
    (v_customer, 'authenticated', 'authenticated',
     'booking-tech-status-v1-customer@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Status Customer","role":"customer","phone":"0800007601"}'),
    (v_other_customer, 'authenticated', 'authenticated',
     'booking-tech-status-v1-other-customer@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Status Other Customer","role":"customer","phone":"0800007602"}'),
    (v_approved, 'authenticated', 'authenticated',
     'booking-tech-status-v1-approved@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Status Approved","role":"technician","phone":"0800007603"}'),
    (v_suspended, 'authenticated', 'authenticated',
     'booking-tech-status-v1-suspended@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Status Suspended","role":"technician","phone":"0800007604"}'),
    (v_rejected, 'authenticated', 'authenticated',
     'booking-tech-status-v1-rejected@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Status Rejected","role":"technician","phone":"0800007605"}'),
    (v_pending, 'authenticated', 'authenticated',
     'booking-tech-status-v1-pending@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Status Pending","role":"technician","phone":"0800007606"}'),
    (v_outsider_technician, 'authenticated', 'authenticated',
     'booking-tech-status-v1-outsider@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Status Outsider","role":"technician","phone":"0800007607"}');

  UPDATE public.technician_profiles
  SET status = 'approved', approved_at = pg_catalog.now()
  WHERE profile_id IN (v_approved, v_suspended, v_rejected,
                       v_pending, v_outsider_technician);

  INSERT INTO public.service_categories (id, name, slug, is_active)
  VALUES (v_category, 'Status Fixture', 'booking-tech-status-v1', true);
  INSERT INTO public.technician_service_categories (technician_profile_id, category_id)
  SELECT technician_id, v_category
  FROM (VALUES (v_approved), (v_suspended), (v_rejected),
               (v_pending), (v_outsider_technician)) AS t(technician_id);

  INSERT INTO public.addresses
    (id, user_id, label, recipient_name, phone, address_line,
     subdistrict, district, province, postal_code, latitude, longitude, is_default)
  VALUES
    (v_customer_address, v_customer, 'Status Fixture', 'Status Customer',
     '0800007601', '1 Status Test Road', 'Test Subdistrict', 'Test District',
     'Test Province', '10760', 13.7563, 100.5018, true),
    (v_other_address, v_other_customer, 'Status Fixture', 'Status Other Customer',
     '0800007602', '2 Status Test Road', 'Test Subdistrict', 'Test District',
     'Test Province', '10761', 13.7500, 100.5000, true);

  PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_customer::text, true);
  FOR v_fixture IN
    SELECT * FROM (VALUES
      ('approved_pending', v_customer, v_approved, v_customer_address),
      ('approved_reject', v_customer, v_approved, v_customer_address),
      ('suspended_pending', v_customer, v_suspended, v_customer_address),
      ('suspended_accepted', v_customer, v_suspended, v_customer_address),
      ('suspended_progress', v_customer, v_suspended, v_customer_address),
      ('suspended_read_accepted', v_customer, v_suspended, v_customer_address),
      ('suspended_read_progress', v_customer, v_suspended, v_customer_address),
      ('suspended_completed', v_customer, v_suspended, v_customer_address),
      ('rejected_pending', v_customer, v_rejected, v_customer_address),
      ('pending_pending', v_customer, v_pending, v_customer_address),
      ('assigned_other_technician', v_customer, v_approved, v_customer_address),
      ('customer_own_pending', v_customer, v_rejected, v_customer_address),
      ('customer_other_booking', v_other_customer, v_approved, v_other_address),
      ('customer_cancel_pending', v_customer, v_rejected, v_customer_address),
      ('customer_cancel_accepted', v_customer, v_rejected, v_customer_address),
      ('redacted_accepted', v_customer, v_approved, v_customer_address)
    ) AS f(fixture_name, customer_id, technician_id, address_id)
  LOOP
    IF v_fixture.customer_id <> v_customer THEN
      PERFORM pg_catalog.set_config(
        'request.jwt.claim.sub', v_fixture.customer_id::text, true
      );
    END IF;
    v_booking_id := public.create_booking(
      v_fixture.technician_id,
      v_category,
      v_fixture.address_id,
      pg_catalog.now() + interval '30 days',
      'Technician status authorization fixture: ' || v_fixture.fixture_name
    );
    INSERT INTO pg_temp.booking_technician_status_fixtures
      (fixture_name, booking_id, customer_id, technician_id)
    VALUES
      (v_fixture.fixture_name, v_booking_id,
       v_fixture.customer_id, v_fixture.technician_id);
    IF v_fixture.customer_id <> v_customer THEN
      PERFORM pg_catalog.set_config('request.jwt.claim.sub', v_customer::text, true);
    END IF;
  END LOOP;

  FOR v_fixture IN
    SELECT * FROM pg_temp.booking_technician_status_fixtures
    WHERE fixture_name IN (
      'suspended_accepted', 'suspended_progress', 'suspended_completed',
      'suspended_read_accepted', 'suspended_read_progress',
      'customer_cancel_accepted', 'redacted_accepted'
    )
  LOOP
    PERFORM pg_catalog.set_config(
      'request.jwt.claim.sub', v_fixture.technician_id::text, true
    );
    PERFORM public.transition_booking(v_fixture.booking_id, 'accepted', NULL);
    IF v_fixture.fixture_name IN (
      'suspended_progress', 'suspended_completed', 'suspended_read_progress'
    ) THEN
      PERFORM public.transition_booking(v_fixture.booking_id, 'in_progress', NULL);
    END IF;
    IF v_fixture.fixture_name = 'suspended_completed' THEN
      PERFORM public.transition_booking(v_fixture.booking_id, 'completed', NULL);
    END IF;
  END LOOP;

  UPDATE public.technician_profiles SET status = 'suspended'
  WHERE profile_id = v_suspended;
  UPDATE public.technician_profiles SET status = 'rejected'
  WHERE profile_id = v_rejected;
  UPDATE public.technician_profiles SET status = 'pending'
  WHERE profile_id = v_pending;

  SELECT booking_id INTO v_booking_id
  FROM pg_temp.booking_technician_status_fixtures
  WHERE fixture_name = 'redacted_accepted';
  UPDATE public.bookings
  SET customer_profile_id = NULL,
      address_id = NULL,
      problem_description = NULL,
      address_label_snapshot = NULL,
      address_recipient_name_snapshot = NULL,
      address_phone_snapshot = NULL,
      address_line_snapshot = NULL,
      address_subdistrict_snapshot = NULL,
      address_district_snapshot = NULL,
      address_province_snapshot = NULL,
      address_postal_code_snapshot = NULL,
      address_additional_details_snapshot = NULL,
      address_latitude_snapshot = NULL,
      address_longitude_snapshot = NULL,
      pii_redacted_at = pg_catalog.now()
  WHERE id = v_booking_id;

  IF NOT EXISTS (
    SELECT 1 FROM public.technician_profiles
    WHERE profile_id = v_approved AND status = 'approved'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.technician_profiles
    WHERE profile_id = v_suspended AND status = 'suspended'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.technician_profiles
    WHERE profile_id = v_rejected AND status = 'rejected'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.technician_profiles
    WHERE profile_id = v_pending AND status = 'pending'
  ) THEN
    RAISE EXCEPTION 'Fixture technician statuses do not match';
  END IF;
END;
$fixture_setup$;
SELECT pass('isolated user, technician-status, and booking fixtures created');

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub', '76000000-0000-4000-8000-000000000003', true
);

SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'approved_pending'), 'accepted', NULL
  )->>'status',
  'accepted',
  'approved technician can accept a pending booking'
);
SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'approved_reject'), 'rejected', 'other'
  )->>'status',
  'rejected',
  'approved technician can reject with an existing allowed reason'
);
SELECT is(
  public.get_booking_details(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'approved_pending')
  )->>'status',
  'accepted',
  'approved technician can read an assigned booking'
);
SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'approved_pending'), 'in_progress', NULL
  )->>'status',
  'in_progress',
  'approved technician can start accepted work'
);
SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'approved_pending'), 'completed', NULL
  )->>'status',
  'completed',
  'approved technician can complete in-progress work'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub', '76000000-0000-4000-8000-000000000004', true
);
SELECT throws_ok(
  $$SELECT public.transition_booking(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'suspended_pending'), 'accepted', NULL)$$,
  '42501', NULL,
  'suspended technician cannot accept a pending booking'
);
SELECT throws_ok(
  $$SELECT public.transition_booking(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'suspended_pending'), 'rejected', 'other')$$,
  '42501', NULL,
  'suspended technician cannot reject a pending booking'
);
SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'suspended_accepted'), 'in_progress', NULL
  )->>'status',
  'in_progress',
  'suspended technician can start previously accepted work'
);
SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'suspended_progress'), 'completed', NULL
  )->>'status',
  'completed',
  'suspended technician can complete work already in progress'
);
SELECT is(
  public.get_booking_details(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'suspended_read_accepted')
  )->>'status',
  'accepted',
  'suspended technician can read an accepted assigned booking'
);
SELECT is(
  public.get_booking_details(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'suspended_read_progress')
  )->>'status',
  'in_progress',
  'suspended technician can read an in-progress assigned booking'
);
SELECT throws_ok(
  $$SELECT public.get_booking_details(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'suspended_pending'))$$,
  '42501', NULL,
  'suspended technician cannot read a pending assigned booking'
);
SELECT throws_ok(
  $$SELECT public.get_booking_details(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'suspended_completed'))$$,
  '42501', NULL,
  'suspended technician cannot read a completed booking'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub', '76000000-0000-4000-8000-000000000005', true
);
SELECT throws_ok(
  $$SELECT public.transition_booking(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'rejected_pending'), 'accepted', NULL)$$,
  '42501', NULL,
  'rejected technician cannot transition an assigned booking'
);
SELECT throws_ok(
  $$SELECT public.get_booking_details(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'rejected_pending'))$$,
  '42501', NULL,
  'rejected technician cannot read assigned booking details'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub', '76000000-0000-4000-8000-000000000006', true
);
SELECT throws_ok(
  $$SELECT public.transition_booking(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'pending_pending'), 'accepted', NULL)$$,
  '42501', NULL,
  'pending technician cannot transition an assigned booking'
);
SELECT throws_ok(
  $$SELECT public.get_booking_details(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'pending_pending'))$$,
  '42501', NULL,
  'pending technician cannot read assigned booking details'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub', '76000000-0000-4000-8000-000000000007', true
);
SELECT throws_ok(
  $$SELECT public.get_booking_details(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'assigned_other_technician'))$$,
  '42501', NULL,
  'approved but unassigned technician cannot read another technician booking'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub', '76000000-0000-4000-8000-000000000001', true
);
SELECT throws_ok(
  $$SELECT public.create_booking(
      '76000000-0000-4000-8000-000000000004'::uuid,
      '77000000-0000-4000-8000-000000000001'::uuid,
      '78000000-0000-4000-8000-000000000001'::uuid,
      pg_catalog.now() + interval '40 days',
      'Suspended technician must not receive a new booking')$$,
  '22023', NULL,
  'customer cannot create a booking for a suspended technician'
);
SELECT is(
  public.get_booking_details(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'customer_own_pending')
  )->>'status',
  'pending',
  'customer can read their own booking'
);
SELECT throws_ok(
  $$SELECT public.get_booking_details(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'customer_other_booking'))$$,
  '42501', NULL,
  'customer cannot read another customer booking'
);
SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'customer_cancel_pending'), 'cancelled', 'customer_request'
  )->>'status',
  'cancelled',
  'customer can cancel own pending booking assigned to a rejected technician'
);
SELECT is(
  public.transition_booking(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'customer_cancel_accepted'), 'cancelled', 'other'
  )->>'status',
  'cancelled',
  'customer can cancel own accepted booking regardless of technician status'
);
SELECT throws_ok(
  $$SELECT public.transition_booking(
      (SELECT booking_id FROM booking_technician_status_fixtures
       WHERE fixture_name = 'customer_other_booking'), 'cancelled', 'other')$$,
  '42501', NULL,
  'customer cannot cancel another customer booking'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub', '76000000-0000-4000-8000-000000000003', true
);
SELECT is(
  public.get_booking_details(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'redacted_accepted')
  )->>'problem_description',
  NULL,
  'PII-redacted booking does not expose problem description to technician'
);
SELECT is(
  public.get_booking_details(
    (SELECT booking_id FROM booking_technician_status_fixtures
     WHERE fixture_name = 'redacted_accepted')
  )->'address',
  'null'::jsonb,
  'PII-redacted booking does not expose address to technician'
);

RESET ROLE;
SELECT ok(
  NOT has_function_privilege('anon',
    'public.get_booking_details(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('anon',
    'public.transition_booking(uuid,text,text)', 'EXECUTE')
  AND NOT has_function_privilege('service_role',
    'public.get_booking_details(uuid)', 'EXECUTE')
  AND NOT has_function_privilege('service_role',
    'public.transition_booking(uuid,text,text)', 'EXECUTE'),
  'anonymous and service_role callers have no execute grants'
);

SET LOCAL ROLE anon;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '', true);
SELECT throws_ok(
  $$SELECT public.get_booking_details('79000000-0000-4000-8000-000000000001'::uuid)$$,
  '42501', NULL,
  'anonymous caller cannot execute booking detail RPC'
);
SELECT throws_ok(
  $$SELECT public.transition_booking(
      '79000000-0000-4000-8000-000000000001'::uuid, 'accepted', NULL)$$,
  '42501', NULL,
  'anonymous caller cannot execute booking transition RPC'
);
RESET ROLE;

SELECT ok(
  (SELECT pg_catalog.count(*) = 2
   FROM pg_catalog.pg_proc p
   WHERE p.oid IN (
     'public.transition_booking(uuid,text,text)'::regprocedure,
     'public.get_booking_details(uuid)'::regprocedure
   )
     AND p.prosecdef
     AND p.proowner = 'postgres'::regrole
     AND p.proconfig @> ARRAY['search_path=""']::text[])
  AND has_function_privilege('authenticated',
    'public.get_booking_details(uuid)', 'EXECUTE')
  AND has_function_privilege('authenticated',
    'public.transition_booking(uuid,text,text)', 'EXECUTE'),
  'RPC owner, SECURITY DEFINER, empty search_path, and authenticated grants are preserved'
);
SELECT ok(
  pg_catalog.strpos(
    pg_catalog.pg_get_functiondef(
      'public.transition_booking(uuid,text,text)'::regprocedure
    ), 'FOR UPDATE'
  ) > 0
  AND pg_catalog.strpos(
    pg_catalog.pg_get_functiondef(
      'public.transition_booking(uuid,text,text)'::regprocedure
    ), 'FOR SHARE'
  ) > 0
  AND pg_catalog.strpos(
    pg_catalog.pg_get_functiondef(
      'public.get_booking_details(uuid)'::regprocedure
    ), 'FOR SHARE'
  ) > 0,
  'transition row lock and technician status locks are retained'
);

SELECT * FROM finish();
ROLLBACK;
