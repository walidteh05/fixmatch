-- Customer-only read RPC tests for approved technicians' active service categories.
-- Synthetic fixtures are scoped to this transaction and rolled back at the end.
BEGIN;
SELECT plan(17);

DO $fixture$
DECLARE
  v_caller constant uuid := '98500000-0000-4000-8000-000000000001';
  v_approved constant uuid := '98500000-0000-4000-8000-000000000002';
  v_pending constant uuid := '98500000-0000-4000-8000-000000000003';
  v_rejected constant uuid := '98500000-0000-4000-8000-000000000004';
  v_suspended constant uuid := '98500000-0000-4000-8000-000000000005';
  v_empty_approved constant uuid := '98500000-0000-4000-8000-000000000006';
  v_unknown constant uuid := '98500000-0000-4000-8000-000000000007';
BEGIN
  IF EXISTS (
       SELECT 1 FROM auth.users
       WHERE id IN (
         v_caller, v_approved, v_pending, v_rejected,
         v_suspended, v_empty_approved, v_unknown
       )
          OR email LIKE 'technician-category-read-v1-%@example.invalid'
     )
     OR EXISTS (
       SELECT 1 FROM public.profiles
       WHERE id IN (
         v_caller, v_approved, v_pending, v_rejected,
         v_suspended, v_empty_approved, v_unknown
       )
     )
     OR EXISTS (
       SELECT 1 FROM public.technician_profiles
       WHERE profile_id IN (
         v_caller, v_approved, v_pending, v_rejected,
         v_suspended, v_empty_approved, v_unknown
       )
     )
     OR EXISTS (
       SELECT 1 FROM public.service_categories
       WHERE id IN (
         '98600000-0000-4000-8000-000000000001'::uuid,
         '98600000-0000-4000-8000-000000000002'::uuid,
         '98600000-0000-4000-8000-000000000003'::uuid
       )
          OR slug IN (
            'technician-category-read-v1-active',
            'technician-category-read-v1-inactive',
            'technician-category-read-v1-unlinked'
          )
          OR name IN (
            'Technician Category Read V1 Active',
            'Technician Category Read V1 Inactive',
            'Technician Category Read V1 Unlinked'
          )
     )
     OR EXISTS (
       SELECT 1 FROM public.technician_service_categories
       WHERE technician_profile_id IN (
         v_approved, v_pending, v_rejected, v_suspended, v_empty_approved
       )
          OR category_id IN (
            '98600000-0000-4000-8000-000000000001'::uuid,
            '98600000-0000-4000-8000-000000000002'::uuid,
            '98600000-0000-4000-8000-000000000003'::uuid
          )
     ) THEN
    RAISE EXCEPTION 'Technician category read fixture collision; no fixture rows were changed';
  END IF;

  INSERT INTO auth.users (
    id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data
  )
  VALUES
    (v_caller, 'authenticated', 'authenticated',
     'technician-category-read-v1-customer@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Category Read V1 Customer","role":"customer"}'),
    (v_approved, 'authenticated', 'authenticated',
     'technician-category-read-v1-approved@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Category Read V1 Approved","role":"technician"}'),
    (v_pending, 'authenticated', 'authenticated',
     'technician-category-read-v1-pending@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Category Read V1 Pending","role":"technician"}'),
    (v_rejected, 'authenticated', 'authenticated',
     'technician-category-read-v1-rejected@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Category Read V1 Rejected","role":"technician"}'),
    (v_suspended, 'authenticated', 'authenticated',
     'technician-category-read-v1-suspended@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Category Read V1 Suspended","role":"technician"}'),
    (v_empty_approved, 'authenticated', 'authenticated',
     'technician-category-read-v1-empty@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Category Read V1 Empty","role":"technician"}');

  INSERT INTO public.service_categories (id, name, slug, is_active)
  VALUES
    ('98600000-0000-4000-8000-000000000001',
     'Technician Category Read V1 Active',
     'technician-category-read-v1-active', true),
    ('98600000-0000-4000-8000-000000000002',
     'Technician Category Read V1 Inactive',
     'technician-category-read-v1-inactive', false),
    ('98600000-0000-4000-8000-000000000003',
     'Technician Category Read V1 Unlinked',
     'technician-category-read-v1-unlinked', true);

  UPDATE public.technician_profiles
  SET status = 'approved', approved_at = pg_catalog.now()
  WHERE profile_id IN (v_approved, v_empty_approved);

  UPDATE public.technician_profiles
  SET status = 'rejected'
  WHERE profile_id = v_rejected;

  UPDATE public.technician_profiles
  SET status = 'suspended'
  WHERE profile_id = v_suspended;

  INSERT INTO public.technician_service_categories
    (technician_profile_id, category_id)
  VALUES
    (v_approved, '98600000-0000-4000-8000-000000000001'),
    (v_approved, '98600000-0000-4000-8000-000000000002'),
    (v_pending, '98600000-0000-4000-8000-000000000001'),
    (v_rejected, '98600000-0000-4000-8000-000000000001'),
    (v_suspended, '98600000-0000-4000-8000-000000000001');

  IF NOT EXISTS (
       SELECT 1 FROM public.profiles
       WHERE id = v_caller AND role = 'customer'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.profiles
       WHERE id = v_approved AND role = 'technician'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.profiles
       WHERE id IN (v_pending, v_rejected, v_suspended, v_empty_approved)
         AND role = 'technician'
       GROUP BY role
       HAVING pg_catalog.count(*) = 4
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.technician_profiles
       WHERE profile_id = v_approved AND status = 'approved'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.technician_profiles
       WHERE profile_id = v_pending AND status = 'pending'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.technician_profiles
       WHERE profile_id = v_rejected AND status = 'rejected'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.technician_profiles
       WHERE profile_id = v_suspended AND status = 'suspended'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.technician_profiles
       WHERE profile_id = v_empty_approved AND status = 'approved'
     )
     OR EXISTS (
       SELECT 1 FROM public.technician_service_categories
       WHERE technician_profile_id = v_empty_approved
     ) THEN
    RAISE EXCEPTION 'Auth trigger did not create the expected fixture roles/statuses';
  END IF;
END;
$fixture$;

SELECT ok(
  pg_catalog.has_function_privilege(
    'authenticated',
    'public.get_technician_service_categories(uuid)',
    'EXECUTE'
  ),
  'authenticated can execute the category read RPC'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege(
    'anon',
    'public.get_technician_service_categories(uuid)',
    'EXECUTE'
  ),
  'anon cannot execute the category read RPC'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege(
    'service_role',
    'public.get_technician_service_categories(uuid)',
    'EXECUTE'
  ),
  'service_role has no effective EXECUTE grant on the category read RPC'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_proc AS p
    CROSS JOIN LATERAL pg_catalog.aclexplode(
      COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
    ) AS acl
    WHERE p.oid =
      'public.get_technician_service_categories(uuid)'::regprocedure
      AND acl.grantee = 0
      AND acl.privilege_type = 'EXECUTE'
  ),
  'PUBLIC has no direct EXECUTE ACL entry'
);
SELECT is(
  (
    SELECT owner.rolname::text
    FROM pg_catalog.pg_proc AS p
    JOIN pg_catalog.pg_roles AS owner ON owner.oid = p.proowner
    WHERE p.oid =
      'public.get_technician_service_categories(uuid)'::regprocedure
  ),
  'postgres',
  'the category read RPC is owned by postgres'
);

SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '98500000-0000-4000-8000-000000000001',
  true
);
SET LOCAL ROLE authenticated;

SELECT results_eq(
  $$SELECT id, name, slug
    FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000002'::uuid)
    ORDER BY name, id$$,
  $$VALUES (
      '98600000-0000-4000-8000-000000000001'::uuid,
      'Technician Category Read V1 Active'::text,
      'technician-category-read-v1-active'::text
    )$$,
  'customer receives the active category linked to the approved technician'
);
SELECT is_empty(
  $$SELECT id FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000002'::uuid)
    WHERE id = '98600000-0000-4000-8000-000000000002'::uuid$$,
  'inactive linked categories are excluded'
);
SELECT is_empty(
  $$SELECT id FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000002'::uuid)
    WHERE id = '98600000-0000-4000-8000-000000000003'::uuid$$,
  'active categories not linked to the technician are excluded'
);
SELECT is_empty(
  $$SELECT * FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000003'::uuid)$$,
  'pending technicians return no categories'
);
SELECT is_empty(
  $$SELECT * FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000004'::uuid)$$,
  'rejected technicians return no categories'
);
SELECT is_empty(
  $$SELECT * FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000005'::uuid)$$,
  'suspended technicians return no categories'
);
SELECT is_empty(
  $$SELECT * FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000007'::uuid)$$,
  'unknown technicians return no categories'
);
SELECT is_empty(
  $$SELECT * FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000006'::uuid)$$,
  'approved technicians without categories return an empty result'
);
SELECT throws_ok(
  $$SELECT * FROM public.get_technician_service_categories(NULL::uuid)$$,
  '22023', NULL,
  'null technician ID is rejected as invalid input'
);
SELECT is(
  (
    SELECT pg_catalog.count(*)::integer
    FROM public.technician_service_categories
    WHERE technician_profile_id = '98500000-0000-4000-8000-000000000002'::uuid
  ),
  0,
  'customer cannot directly read another technician service associations'
);

RESET ROLE;

SET LOCAL ROLE anon;
SELECT pg_catalog.set_config('request.jwt.claim.sub', '', true);
SELECT throws_ok(
  $$SELECT * FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000002'::uuid)$$,
  '42501', NULL,
  'unauthenticated caller cannot execute the category read RPC'
);
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub',
  '98500000-0000-4000-8000-000000000002',
  true
);
SELECT throws_ok(
  $$SELECT * FROM public.get_technician_service_categories(
      '98500000-0000-4000-8000-000000000002'::uuid)$$,
  '42501', NULL,
  'technician role cannot use the customer category read RPC'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
