-- Signup-trigger regression coverage for the Existing Auth User Profile
-- Backfill migration. This suite does not execute the migration's historical
-- backfill branch; that branch requires a separate disposable pre-migration
-- Local database with an Auth user lacking a profile.
-- Synthetic Auth/profile fixtures are rolled back with this transaction.
BEGIN;
SELECT plan(50);

SELECT ok(
  pg_catalog.to_regprocedure('public.handle_new_user()') IS NOT NULL,
  'signup trigger function exists'
);
SELECT ok(
  (SELECT p.prosecdef FROM pg_catalog.pg_proc AS p
   WHERE p.oid = 'public.handle_new_user()'::regprocedure),
  'signup trigger function is SECURITY DEFINER'
);
SELECT ok(
  (SELECT 'search_path=""' = ANY (p.proconfig)
   FROM pg_catalog.pg_proc AS p
   WHERE p.oid = 'public.handle_new_user()'::regprocedure),
  'signup trigger function pins an empty search_path'
);
SELECT is(
  (SELECT r.rolname::text FROM pg_catalog.pg_proc AS p
   JOIN pg_catalog.pg_roles AS r ON r.oid = p.proowner
   WHERE p.oid = 'public.handle_new_user()'::regprocedure),
  'postgres',
  'signup trigger function is owned by postgres'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'public.handle_new_user()', 'EXECUTE'),
  'anon cannot directly execute the signup trigger function'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('authenticated', 'public.handle_new_user()', 'EXECUTE'),
  'authenticated cannot directly execute the signup trigger function'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('service_role', 'public.handle_new_user()', 'EXECUTE'),
  'service_role has no direct EXECUTE grant on the signup trigger function'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_proc AS p
    CROSS JOIN LATERAL pg_catalog.aclexplode(
      COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
    ) AS acl
    WHERE p.oid = 'public.handle_new_user()'::regprocedure
      AND acl.grantee = 0
      AND acl.privilege_type = 'EXECUTE'
  ),
  'PUBLIC has no direct EXECUTE grant on the signup trigger function'
);
SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_trigger AS trigger_row
    WHERE trigger_row.tgrelid = 'auth.users'::regclass
      AND trigger_row.tgfoid = 'public.handle_new_user()'::regprocedure
      AND NOT trigger_row.tgisinternal
  ),
  'Auth user signup trigger remains installed'
);
SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_trigger AS trigger_row
    WHERE trigger_row.tgrelid = 'auth.users'::regclass
      AND trigger_row.tgfoid = 'public.handle_new_user()'::regprocedure
      AND trigger_row.tgenabled = 'O'
      AND NOT trigger_row.tgisinternal
  ),
  'Auth user signup trigger is enabled'
);
SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_trigger AS trigger_row
    JOIN pg_catalog.pg_proc AS function_row ON function_row.oid = trigger_row.tgfoid
    WHERE trigger_row.tgrelid = 'auth.users'::regclass
      AND function_row.proname = 'booking_account_delete_redact'
      AND NOT trigger_row.tgisinternal
  ),
  'account deletion redaction trigger remains installed'
);
SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_trigger AS trigger_row
    JOIN pg_catalog.pg_proc AS function_row ON function_row.oid = trigger_row.tgfoid
    WHERE trigger_row.tgrelid = 'auth.users'::regclass
      AND function_row.proname = 'booking_account_delete_redact'
      AND trigger_row.tgenabled = 'O'
      AND NOT trigger_row.tgisinternal
  ),
  'account deletion redaction trigger remains enabled'
);

DO $fixture$
DECLARE
  v_customer constant uuid := '99700000-0000-4000-8000-000000000001';
  v_technician constant uuid := '99700000-0000-4000-8000-000000000002';
  v_admin_spoof constant uuid := '99700000-0000-4000-8000-000000000003';
  v_existing_customer constant uuid := '99700000-0000-4000-8000-000000000004';
  v_role_conflict constant uuid := '99700000-0000-4000-8000-000000000005';
  v_missing_application constant uuid := '99700000-0000-4000-8000-000000000006';
  v_approved constant uuid := '99700000-0000-4000-8000-000000000007';
  v_pending constant uuid := '99700000-0000-4000-8000-000000000008';
  v_rejected constant uuid := '99700000-0000-4000-8000-000000000009';
  v_suspended constant uuid := '99700000-0000-4000-8000-000000000010';
  v_numeric_zero constant uuid := '99700000-0000-4000-8000-000000000011';
  v_numeric_malformed constant uuid := '99700000-0000-4000-8000-000000000012';
  v_numeric_negative constant uuid := '99700000-0000-4000-8000-000000000013';
  v_numeric_overflow constant uuid := '99700000-0000-4000-8000-000000000014';
BEGIN
  IF EXISTS (
    SELECT 1 FROM auth.users
    WHERE id IN (
      v_customer, v_technician, v_admin_spoof, v_existing_customer,
      v_role_conflict, v_missing_application, v_approved, v_pending,
      v_rejected, v_suspended, v_numeric_zero, v_numeric_malformed,
      v_numeric_negative, v_numeric_overflow
    )
       OR email LIKE 'existing-auth-backfill-v1-%@example.invalid'
  ) THEN
    RAISE EXCEPTION 'Existing Auth backfill fixture collision; no fixture rows were changed';
  END IF;

  INSERT INTO auth.users (
    id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data
  )
  VALUES
    (v_customer, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-customer@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Backfill Test Customer","phone":"0800009901","role":"customer"}'),
    (v_technician, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-technician@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Backfill Test Technician","phone":"0800009902","role":"technician","status":"approved","approved_at":"2026-12-01T00:00:00Z","years_experience":"7","service_radius_km":"35"}'),
    (v_admin_spoof, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-admin@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Backfill Test Admin Spoof","role":"admin","is_admin":true}'),
    (v_existing_customer, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-existing-customer@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Original Customer","phone":"0800009904","role":"customer"}'),
    (v_role_conflict, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-role-conflict@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Role Conflict Customer","role":"customer"}'),
    (v_missing_application, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-missing-application@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Missing Application Technician","role":"technician"}'),
    (v_approved, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-approved@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Existing Approved Technician","role":"technician"}'),
    (v_pending, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-pending@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Existing Pending Technician","role":"technician"}'),
    (v_rejected, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-rejected@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Existing Rejected Technician","role":"technician"}'),
    (v_suspended, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-suspended@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Existing Suspended Technician","role":"technician"}'),
    (v_numeric_zero, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-numeric-zero@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"role":"technician","years_experience":"0","service_radius_km":"0"}'),
    (v_numeric_malformed, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-numeric-malformed@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"role":"technician","years_experience":"7years","service_radius_km":"nearby"}'),
    (v_numeric_negative, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-numeric-negative@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"role":"technician","years_experience":"-1","service_radius_km":"-5"}'),
    (v_numeric_overflow, 'authenticated', 'authenticated',
     'existing-auth-backfill-v1-numeric-overflow@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"role":"technician","years_experience":"2147483648","service_radius_km":"2147483648"}');

  UPDATE public.profiles
  SET full_name = 'Preserved Customer Name', phone = '0800009914'
  WHERE id = v_existing_customer;

  UPDATE public.technician_profiles
  SET status = CASE profile_id
    WHEN v_approved THEN 'approved'
    WHEN v_pending THEN 'pending'
    WHEN v_rejected THEN 'rejected'
    WHEN v_suspended THEN 'suspended'
  END,
  approved_at = CASE WHEN profile_id = v_approved THEN pg_catalog.now() ELSE NULL END
  WHERE profile_id IN (v_approved, v_pending, v_rejected, v_suspended);

  DELETE FROM public.technician_profiles
  WHERE profile_id = v_missing_application;
END;
$fixture$;

-- Invoke the installed trigger function on repeat events to exercise its
-- ON CONFLICT path and preservation/error behavior without altering auth.users.
CREATE TEMP TABLE existing_auth_trigger_events (
  id uuid NOT NULL,
  email text,
  raw_user_meta_data jsonb NOT NULL
) ON COMMIT DROP;
CREATE TRIGGER existing_auth_trigger_events_after_insert
  AFTER INSERT ON existing_auth_trigger_events
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

INSERT INTO existing_auth_trigger_events (id, email, raw_user_meta_data)
VALUES (
  '99700000-0000-4000-8000-000000000001',
  'existing-auth-backfill-v1-customer@example.invalid',
  '{"full_name":"Overwrite Attempt","phone":"0800009991","role":"customer"}'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000001'::uuid),
  'customer',
  'customer signup creates a customer profile'
);
SELECT is(
  (SELECT full_name FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000001'::uuid),
  'Backfill Test Customer',
  'new customer profile uses allowed display metadata'
);
SELECT is(
  (SELECT phone FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000001'::uuid),
  '0800009901',
  'new customer profile uses allowed display phone metadata'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000001'::uuid),
  0,
  'customer signup does not create a technician profile'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000002'::uuid),
  'technician',
  'Technician signup creates a Technician account type'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000002'::uuid),
  1,
  'Technician signup creates one application profile'
);
SELECT is(
  (SELECT status FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000002'::uuid),
  'pending',
  'metadata status cannot approve a new Technician'
);
SELECT ok(
  (SELECT approved_at IS NULL FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000002'::uuid),
  'metadata approved_at is ignored for a new Technician'
);
SELECT is(
  (SELECT years_experience FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000002'::uuid),
  7,
  'valid numeric years_experience metadata is parsed'
);
SELECT is(
  (SELECT service_radius_km FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000002'::uuid),
  35,
  'valid numeric service_radius_km metadata is parsed'
);
SELECT is(
  (SELECT years_experience FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000011'::uuid),
  0,
  'zero years_experience is preserved'
);
SELECT is(
  (SELECT service_radius_km FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000011'::uuid),
  15,
  'zero service_radius_km uses the implementation default'
);
SELECT is(
  (SELECT years_experience FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000012'::uuid),
  0,
  'malformed years_experience uses the implementation default'
);
SELECT is(
  (SELECT service_radius_km FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000012'::uuid),
  15,
  'malformed service_radius_km uses the implementation default'
);
SELECT is(
  (SELECT years_experience FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000013'::uuid),
  0,
  'negative years_experience uses the implementation default'
);
SELECT is(
  (SELECT service_radius_km FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000013'::uuid),
  15,
  'negative service_radius_km uses the implementation default'
);
SELECT is(
  (SELECT years_experience FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000014'::uuid),
  0,
  'overflow years_experience uses the implementation default without an exception'
);
SELECT is(
  (SELECT service_radius_km FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000014'::uuid),
  15,
  'overflow service_radius_km uses the implementation default without an exception'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000003'::uuid),
  'customer',
  'metadata role=admin cannot create an Admin profile'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000003'::uuid),
  0,
  'metadata role=admin does not create a Technician profile'
);
SELECT is(
  (SELECT count(*)::integer FROM private.admin_users
   WHERE user_id = '99700000-0000-4000-8000-000000000003'::uuid),
  0,
  'metadata role=admin and is_admin do not create an Admin grant'
);
SELECT is(
  (SELECT count(*)::integer FROM private.admin_users
   WHERE user_id = '99700000-0000-4000-8000-000000000002'::uuid),
  0,
  'Technician signup does not create an Admin grant'
);

SELECT is(
  (SELECT full_name FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000004'::uuid),
  'Preserved Customer Name',
  'existing customer profile display name is not overwritten'
);
SELECT is(
  (SELECT phone FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000004'::uuid),
  '0800009914',
  'existing customer profile phone is not overwritten'
);
SELECT is(
  (SELECT count(*)::integer FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000004'::uuid),
  1,
  'repeated trigger event does not create a duplicate customer profile'
);

INSERT INTO existing_auth_trigger_events (id, email, raw_user_meta_data)
VALUES
  ('99700000-0000-4000-8000-000000000007', 'approved@example.invalid', '{"role":"technician"}'),
  ('99700000-0000-4000-8000-000000000008', 'pending@example.invalid', '{"role":"technician"}'),
  ('99700000-0000-4000-8000-000000000009', 'rejected@example.invalid', '{"role":"technician"}'),
  ('99700000-0000-4000-8000-000000000010', 'suspended@example.invalid', '{"role":"technician"}');
SELECT is(
  (SELECT status FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000007'::uuid),
  'approved',
  'existing approved Technician remains approved'
);
SELECT is(
  (SELECT status FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000008'::uuid),
  'pending',
  'existing pending Technician remains pending'
);
SELECT is(
  (SELECT status FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000009'::uuid),
  'rejected',
  'existing rejected Technician remains rejected'
);
SELECT is(
  (SELECT status FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000010'::uuid),
  'suspended',
  'existing suspended Technician remains suspended'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000007'::uuid),
  1,
  'repeated trigger event does not create a duplicate Technician profile'
);

SELECT throws_ok(
  $$INSERT INTO pg_temp.existing_auth_trigger_events (id, email, raw_user_meta_data)
    VALUES ('99700000-0000-4000-8000-000000000005'::uuid,
      'role-conflict@example.invalid', '{"role":"technician"}'::jsonb)$$,
  '23514',
  'Auth signup aborted: existing profile conflicts with requested account type',
  'existing customer role conflicting with metadata raises without overwrite'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000005'::uuid),
  'customer',
  'role conflict leaves existing customer role unchanged'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000005'::uuid),
  0,
  'role conflict does not create a Technician profile'
);
SELECT throws_ok(
  $$INSERT INTO pg_temp.existing_auth_trigger_events (id, email, raw_user_meta_data)
    VALUES ('99700000-0000-4000-8000-000000000006'::uuid,
      'missing-application@example.invalid', '{"role":"technician"}'::jsonb)$$,
  '23514',
  'Auth signup aborted: existing Technician profile has no technician application',
  'existing Technician role without application raises instead of silent repair'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99700000-0000-4000-8000-000000000006'::uuid),
  'technician',
  'missing-application conflict leaves existing role unchanged'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99700000-0000-4000-8000-000000000006'::uuid),
  0,
  'trigger does not silently repair a missing Technician application'
);
SELECT throws_ok(
  $$UPDATE public.profiles
    SET role = 'admin'
    WHERE id = '99700000-0000-4000-8000-000000000003'::uuid$$,
  '23514', NULL,
  'profiles role constraint continues to reject an Admin role'
);
SELECT is(
  (SELECT count(*)::integer
   FROM auth.users AS auth_user
   WHERE auth_user.id IN (
     '99700000-0000-4000-8000-000000000001'::uuid,
     '99700000-0000-4000-8000-000000000002'::uuid,
     '99700000-0000-4000-8000-000000000003'::uuid,
     '99700000-0000-4000-8000-000000000004'::uuid,
     '99700000-0000-4000-8000-000000000005'::uuid,
     '99700000-0000-4000-8000-000000000006'::uuid,
     '99700000-0000-4000-8000-000000000007'::uuid,
     '99700000-0000-4000-8000-000000000008'::uuid,
     '99700000-0000-4000-8000-000000000009'::uuid,
     '99700000-0000-4000-8000-000000000010'::uuid,
     '99700000-0000-4000-8000-000000000011'::uuid,
     '99700000-0000-4000-8000-000000000012'::uuid,
     '99700000-0000-4000-8000-000000000013'::uuid,
     '99700000-0000-4000-8000-000000000014'::uuid
   )
     AND NOT EXISTS (
       SELECT 1 FROM public.profiles AS profile WHERE profile.id = auth_user.id
     )),
  0,
  'all signup fixtures have profiles'
);

SELECT * FROM finish();
ROLLBACK;
