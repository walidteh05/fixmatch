-- Cleanup is deliberately restricted to the fixed synthetic fixture IDs and emails below.
DO $cleanup$
DECLARE
  v_user_ids uuid[] := ARRAY[
    '91000000-0000-4000-8000-000000000001'::uuid,
    '91000000-0000-4000-8000-000000000002'::uuid,
    '91000000-0000-4000-8000-000000000003'::uuid,
    '91000000-0000-4000-8000-000000000004'::uuid
  ];
  v_emails text[] := ARRAY[
    'booking-concurrency-v2-cancel@example.invalid',
    'booking-concurrency-v2-delete-accept@example.invalid',
    'booking-concurrency-v2-delete-cancel@example.invalid',
    'booking-concurrency-v2-technician@example.invalid'
  ];
BEGIN
  -- All four synthetic bookings are checked below: three legacy races and
  -- the duplicate-accept race added to the current suite.
  -- Do not remove fixtures while any A/B race query is still running or idle.
  -- The runner must wait for every child process before invoking this file.
  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_stat_activity activity
    WHERE activity.pid <> pg_catalog.pg_backend_pid()
      AND (
        -- Every A/B worker connects as the runtime's postgres role. Blocking
        -- all other postgres client sessions also closes the startup window
        -- before those scripts set their identifying application_name.
        (
          activity.usename = current_user
          AND activity.datname = current_database()
          AND activity.backend_type = 'client backend'
        )
        OR
        activity.application_name LIKE 'fixmatch-ac-%'
        OR activity.application_name LIKE 'booking-concurrency-v2-accept-delete-%'
        OR activity.application_name LIKE 'booking-concurrency-v2-cancel-delete-%'
        OR activity.application_name LIKE 'fixmatch-duplicate-accept-%'
        -- Catch the brief interval before a race query sets application_name.
        OR activity.query LIKE '%94000000-0000-4000-8000-000000000001%'
        OR activity.query LIKE '%94000000-0000-4000-8000-000000000002%'
        OR activity.query LIKE '%94000000-0000-4000-8000-000000000003%'
        OR activity.query LIKE '%94000000-0000-4000-8000-000000000004%'
      )
  ) THEN
    RAISE EXCEPTION 'Cleanup blocked: Booking concurrency sessions are still connected';
  END IF;

  -- Required fixture identities must still match their synthetic Auth/Profile rows.
  -- The two deletion-race customers may be absent only after their tested delete.
  IF EXISTS (
    WITH expected_users(id, email, profile_role, required) AS (
      VALUES
        ('91000000-0000-4000-8000-000000000001'::uuid, 'booking-concurrency-v2-cancel@example.invalid', 'customer', true),
        ('91000000-0000-4000-8000-000000000002'::uuid, 'booking-concurrency-v2-delete-accept@example.invalid', 'customer', false),
        ('91000000-0000-4000-8000-000000000003'::uuid, 'booking-concurrency-v2-delete-cancel@example.invalid', 'customer', false),
        ('91000000-0000-4000-8000-000000000004'::uuid, 'booking-concurrency-v2-technician@example.invalid', 'technician', true)
    )
    SELECT 1
    FROM expected_users expected
    LEFT JOIN auth.users actual ON actual.id = expected.id
    WHERE (expected.required AND actual.id IS NULL)
       OR (actual.id IS NOT NULL AND (
         actual.email IS DISTINCT FROM expected.email
         OR actual.role IS DISTINCT FROM 'authenticated'
         OR actual.raw_user_meta_data ->> 'role' IS DISTINCT FROM expected.profile_role
       ))
  ) OR EXISTS (
    WITH expected_users(id, profile_role) AS (
      VALUES
        ('91000000-0000-4000-8000-000000000001'::uuid, 'customer'),
        ('91000000-0000-4000-8000-000000000002'::uuid, 'customer'),
        ('91000000-0000-4000-8000-000000000003'::uuid, 'customer'),
        ('91000000-0000-4000-8000-000000000004'::uuid, 'technician')
    )
    SELECT 1
    FROM expected_users expected
    JOIN auth.users actual ON actual.id = expected.id
    LEFT JOIN public.profiles profile ON profile.id = expected.id
    WHERE profile.id IS NULL OR profile.role IS DISTINCT FROM expected.profile_role
  ) OR EXISTS (
    SELECT 1 FROM public.profiles profile
    WHERE profile.id = ANY(v_user_ids)
      AND NOT EXISTS (SELECT 1 FROM auth.users user_row WHERE user_row.id = profile.id)
  ) OR EXISTS (
    SELECT 1 FROM public.technician_profiles technician
    WHERE technician.profile_id = ANY(v_user_ids)
      AND technician.profile_id <> '91000000-0000-4000-8000-000000000004'::uuid
  ) OR NOT EXISTS (
    SELECT 1
    FROM public.profiles profile
    JOIN public.technician_profiles technician ON technician.profile_id = profile.id
    WHERE profile.id = '91000000-0000-4000-8000-000000000004'::uuid
      AND profile.role = 'technician'
      AND technician.status = 'approved'
      AND technician.approved_at IS NOT NULL
  ) OR NOT EXISTS (
    SELECT 1 FROM public.service_categories category
    WHERE category.id = '92000000-0000-4000-8000-000000000001'::uuid
      AND category.name = 'Concurrency Fixture V2'
      AND category.slug = 'booking-concurrency-v2-fixture'
      AND category.is_active
  ) OR NOT EXISTS (
    SELECT 1 FROM public.technician_service_categories link
    WHERE link.technician_profile_id = '91000000-0000-4000-8000-000000000004'::uuid
      AND link.category_id = '92000000-0000-4000-8000-000000000001'::uuid
  ) OR EXISTS (
    SELECT 1 FROM public.technician_service_categories link
    WHERE link.category_id = '92000000-0000-4000-8000-000000000001'::uuid
      AND link.technician_profile_id <> '91000000-0000-4000-8000-000000000004'::uuid
  ) OR EXISTS (
    SELECT 1 FROM public.bookings booking
    WHERE booking.service_category_id = '92000000-0000-4000-8000-000000000001'::uuid
      AND booking.id NOT IN (
        '94000000-0000-4000-8000-000000000001'::uuid,
        '94000000-0000-4000-8000-000000000002'::uuid,
        '94000000-0000-4000-8000-000000000003'::uuid,
        '94000000-0000-4000-8000-000000000004'::uuid
      )
  ) OR EXISTS (
    SELECT 1 FROM public.bookings booking
    WHERE booking.address_id IN (
        '93000000-0000-4000-8000-000000000001'::uuid,
        '93000000-0000-4000-8000-000000000002'::uuid,
        '93000000-0000-4000-8000-000000000003'::uuid
      )
      AND booking.id NOT IN (
        '94000000-0000-4000-8000-000000000001'::uuid,
        '94000000-0000-4000-8000-000000000002'::uuid,
        '94000000-0000-4000-8000-000000000003'::uuid,
        '94000000-0000-4000-8000-000000000004'::uuid
      )
  ) THEN
    RAISE EXCEPTION 'Cleanup fixture Auth/Profile/Technician/Category identity check failed; no rows were deleted';
  END IF;

  -- The three legacy race rows must be present and in an allowed final state.
  IF NOT EXISTS (SELECT 1 FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000001'::uuid)
     OR EXISTS (SELECT 1 FROM public.bookings b
       WHERE b.id='94000000-0000-4000-8000-000000000001'::uuid
         AND NOT (
           b.customer_profile_id='91000000-0000-4000-8000-000000000001'::uuid
           AND b.technician_profile_id='91000000-0000-4000-8000-000000000004'::uuid
           AND b.service_category_id='92000000-0000-4000-8000-000000000001'::uuid
           AND b.address_id='93000000-0000-4000-8000-000000000001'::uuid
           AND b.problem_description='accept/cancel concurrency fixture v2'
           AND b.pii_redacted_at IS NULL
           AND ((b.status='pending' AND b.accepted_at IS NULL AND b.cancelled_at IS NULL)
             OR (b.status='accepted' AND b.accepted_at IS NOT NULL AND b.cancelled_at IS NULL)
              OR (b.status='cancelled' AND b.cancelled_at IS NOT NULL
               AND b.cancellation_reason_code='other'))
         ))
     OR NOT EXISTS (SELECT 1 FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000002'::uuid)
     OR EXISTS (SELECT 1 FROM public.bookings b
       WHERE b.id='94000000-0000-4000-8000-000000000002'::uuid
         AND NOT (
           b.technician_profile_id='91000000-0000-4000-8000-000000000004'::uuid
           AND b.service_category_id='92000000-0000-4000-8000-000000000001'::uuid
           AND ((b.customer_profile_id='91000000-0000-4000-8000-000000000002'::uuid
               AND EXISTS (SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000002'::uuid)
               AND b.address_id='93000000-0000-4000-8000-000000000002'::uuid
               AND b.problem_description='accept/delete concurrency fixture v2'
               AND b.pii_redacted_at IS NULL
               AND ((b.status='pending' AND b.accepted_at IS NULL)
                 OR (b.status='accepted' AND b.accepted_at IS NOT NULL)))
             OR (b.customer_profile_id IS NULL
               AND NOT EXISTS (SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000002'::uuid)
               AND NOT EXISTS (SELECT 1 FROM public.profiles WHERE id='91000000-0000-4000-8000-000000000002'::uuid)
               AND b.address_id IS NULL AND b.problem_description IS NULL
               AND b.address_label_snapshot IS NULL
               AND b.address_recipient_name_snapshot IS NULL
               AND b.address_phone_snapshot IS NULL
               AND b.address_line_snapshot IS NULL
               AND b.address_subdistrict_snapshot IS NULL
               AND b.address_district_snapshot IS NULL
               AND b.address_province_snapshot IS NULL
               AND b.address_postal_code_snapshot IS NULL
               AND b.address_additional_details_snapshot IS NULL
               AND b.rejection_reason_detail IS NULL
               AND b.cancellation_reason_detail IS NULL
               AND b.status='cancelled' AND b.cancellation_reason_code='account_deleted'
               AND b.pii_redacted_at IS NOT NULL))
         ))
     OR NOT EXISTS (SELECT 1 FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000003'::uuid)
     OR EXISTS (SELECT 1 FROM public.bookings b
       WHERE b.id='94000000-0000-4000-8000-000000000003'::uuid
         AND NOT (
           b.technician_profile_id='91000000-0000-4000-8000-000000000004'::uuid
           AND b.service_category_id='92000000-0000-4000-8000-000000000001'::uuid
           AND ((b.customer_profile_id='91000000-0000-4000-8000-000000000003'::uuid
               AND EXISTS (SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000003'::uuid)
               AND b.address_id='93000000-0000-4000-8000-000000000003'::uuid
               AND b.problem_description='cancel/delete concurrency fixture v2'
               AND b.pii_redacted_at IS NULL
               AND ((b.status='pending' AND b.cancelled_at IS NULL)
                 OR (b.status='cancelled' AND b.cancelled_at IS NOT NULL
                   AND b.cancellation_reason_code='other')))
             OR (b.customer_profile_id IS NULL
               AND NOT EXISTS (SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000003'::uuid)
               AND NOT EXISTS (SELECT 1 FROM public.profiles WHERE id='91000000-0000-4000-8000-000000000003'::uuid)
               AND b.address_id IS NULL AND b.problem_description IS NULL
               AND b.address_label_snapshot IS NULL
               AND b.address_recipient_name_snapshot IS NULL
               AND b.address_phone_snapshot IS NULL
               AND b.address_line_snapshot IS NULL
               AND b.address_subdistrict_snapshot IS NULL
               AND b.address_district_snapshot IS NULL
               AND b.address_province_snapshot IS NULL
               AND b.address_postal_code_snapshot IS NULL
               AND b.address_additional_details_snapshot IS NULL
               AND b.rejection_reason_detail IS NULL
               AND b.cancellation_reason_detail IS NULL
               AND b.status='cancelled' AND b.cancellation_reason_code='other'
               AND b.pii_redacted_at IS NOT NULL))
         )) THEN
    RAISE EXCEPTION 'Cleanup booking status/relationship check failed; no rows were deleted';
  END IF;

  IF EXISTS (SELECT 1 FROM auth.users WHERE
       (id='91000000-0000-4000-8000-000000000001' AND email IS DISTINCT FROM 'booking-concurrency-v2-cancel@example.invalid')
    OR (id='91000000-0000-4000-8000-000000000002' AND email IS DISTINCT FROM 'booking-concurrency-v2-delete-accept@example.invalid')
    OR (id='91000000-0000-4000-8000-000000000003' AND email IS DISTINCT FROM 'booking-concurrency-v2-delete-cancel@example.invalid')
    OR (id='91000000-0000-4000-8000-000000000004' AND email IS DISTINCT FROM 'booking-concurrency-v2-technician@example.invalid'))
     OR EXISTS (SELECT 1 FROM auth.users WHERE
       (email='booking-concurrency-v2-cancel@example.invalid' AND id<>'91000000-0000-4000-8000-000000000001')
    OR (email='booking-concurrency-v2-delete-accept@example.invalid' AND id<>'91000000-0000-4000-8000-000000000002')
    OR (email='booking-concurrency-v2-delete-cancel@example.invalid' AND id<>'91000000-0000-4000-8000-000000000003')
    OR (email='booking-concurrency-v2-technician@example.invalid' AND id<>'91000000-0000-4000-8000-000000000004'))
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE slug='booking-concurrency-v2-fixture'
         AND id<>'92000000-0000-4000-8000-000000000001')
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE id='92000000-0000-4000-8000-000000000001'
         AND slug<>'booking-concurrency-v2-fixture')
     OR EXISTS (SELECT 1 FROM public.addresses WHERE
       (id='93000000-0000-4000-8000-000000000001' AND user_id<>'91000000-0000-4000-8000-000000000001')
    OR (id='93000000-0000-4000-8000-000000000002' AND user_id<>'91000000-0000-4000-8000-000000000002')
    OR (id='93000000-0000-4000-8000-000000000003' AND user_id<>'91000000-0000-4000-8000-000000000003'))
     OR EXISTS (SELECT 1 FROM public.addresses
       WHERE user_id = ANY(v_user_ids)
         AND id NOT IN (
           '93000000-0000-4000-8000-000000000001'::uuid,
           '93000000-0000-4000-8000-000000000002'::uuid,
           '93000000-0000-4000-8000-000000000003'::uuid
         ))
     OR EXISTS (SELECT 1 FROM public.bookings b
       WHERE (b.customer_profile_id = ANY(v_user_ids)
           OR b.technician_profile_id = ANY(v_user_ids))
         AND b.id NOT IN (
           '94000000-0000-4000-8000-000000000001'::uuid,
           '94000000-0000-4000-8000-000000000002'::uuid,
           '94000000-0000-4000-8000-000000000003'::uuid,
           '94000000-0000-4000-8000-000000000004'::uuid
         ))
     OR EXISTS (SELECT 1 FROM public.technician_service_categories
       WHERE technician_profile_id='91000000-0000-4000-8000-000000000004'
         AND (technician_profile_id, category_id) IS DISTINCT FROM
           ('91000000-0000-4000-8000-000000000004'::uuid,
            '92000000-0000-4000-8000-000000000001'::uuid))
     OR NOT EXISTS (SELECT 1 FROM public.bookings b
       WHERE b.id='94000000-0000-4000-8000-000000000004'::uuid
         AND b.customer_profile_id='91000000-0000-4000-8000-000000000001'::uuid
         AND b.technician_profile_id='91000000-0000-4000-8000-000000000004'::uuid
         AND b.service_category_id='92000000-0000-4000-8000-000000000001'::uuid
         AND b.address_id='93000000-0000-4000-8000-000000000001'::uuid
         AND b.problem_description='duplicate accept concurrency fixture v2'
         AND ((b.status='pending' AND b.accepted_at IS NULL)
           OR (b.status='accepted' AND b.accepted_at IS NOT NULL))) THEN
    RAISE EXCEPTION 'Cleanup safety check failed; no rows were deleted';
  END IF;
  DELETE FROM public.bookings WHERE id IN (
    '94000000-0000-4000-8000-000000000001'::uuid,
    '94000000-0000-4000-8000-000000000002'::uuid,
    '94000000-0000-4000-8000-000000000003'::uuid,
    '94000000-0000-4000-8000-000000000004'::uuid);
  DELETE FROM public.technician_service_categories
    WHERE technician_profile_id='91000000-0000-4000-8000-000000000004'
      AND category_id='92000000-0000-4000-8000-000000000001';
  DELETE FROM public.addresses WHERE id IN (
    '93000000-0000-4000-8000-000000000001'::uuid,
    '93000000-0000-4000-8000-000000000002'::uuid,
    '93000000-0000-4000-8000-000000000003'::uuid);
  DELETE FROM auth.users WHERE
       (id='91000000-0000-4000-8000-000000000001' AND email='booking-concurrency-v2-cancel@example.invalid')
    OR (id='91000000-0000-4000-8000-000000000002' AND email='booking-concurrency-v2-delete-accept@example.invalid')
    OR (id='91000000-0000-4000-8000-000000000003' AND email='booking-concurrency-v2-delete-cancel@example.invalid')
    OR (id='91000000-0000-4000-8000-000000000004' AND email='booking-concurrency-v2-technician@example.invalid');
  DELETE FROM public.service_categories
    WHERE id='92000000-0000-4000-8000-000000000001'
      AND slug='booking-concurrency-v2-fixture';
END;
$cleanup$;
