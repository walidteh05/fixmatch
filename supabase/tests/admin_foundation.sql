-- Admin foundation authorization and data-isolation tests.
-- Synthetic Auth/admin/audit fixtures are rolled back with this transaction.
BEGIN;
SELECT plan(67);

SELECT ok(
  pg_catalog.to_regnamespace('private') IS NOT NULL,
  'private schema exists'
);
SELECT has_table('private', 'admin_users', 'Admin grants table exists');
SELECT has_table('private', 'admin_audit_logs', 'Admin audit table exists');
SELECT has_column('private', 'admin_users', 'grant_id', 'grant ID is recorded');
SELECT has_column('private', 'admin_users', 'user_id', 'Admin Auth user is recorded');
SELECT has_column('private', 'admin_users', 'granted_at', 'grant timestamp is recorded');
SELECT has_column('private', 'admin_users', 'revoked_at', 'revocation timestamp is recorded');
SELECT has_column('private', 'admin_users', 'revocation_reason', 'revocation reason is supported');
SELECT has_column('private', 'admin_audit_logs', 'audit_id', 'audit ID is recorded');
SELECT has_column('private', 'admin_audit_logs', 'actor_user_id', 'audit actor is recorded');
SELECT has_column('private', 'admin_audit_logs', 'action_type', 'audit action is recorded');
SELECT has_column('private', 'admin_audit_logs', 'booking_id', 'booking identifier is supported');
SELECT has_column('private', 'admin_audit_logs', 'reason_code', 'audit reason code is supported');
SELECT has_column('private', 'admin_audit_logs', 'reason', 'audit reason is supported');
SELECT has_column('private', 'admin_audit_logs', 'previous_technician_profile_id', 'previous technician is supported');
SELECT has_column('private', 'admin_audit_logs', 'new_technician_profile_id', 'new technician is supported');
SELECT has_column('private', 'admin_audit_logs', 'previous_booking_status', 'previous booking status is supported');
SELECT has_column('private', 'admin_audit_logs', 'new_booking_status', 'new booking status is supported');
SELECT has_column('private', 'admin_audit_logs', 'occurred_at', 'audit timestamp is recorded');
SELECT has_column('private', 'admin_audit_logs', 'metadata', 'minimal structured metadata is supported');

SELECT ok(
  (SELECT c.relrowsecurity FROM pg_catalog.pg_class AS c
   WHERE c.oid = 'private.admin_users'::regclass),
  'Admin grants table has RLS enabled'
);
SELECT ok(
  (SELECT c.relrowsecurity FROM pg_catalog.pg_class AS c
   WHERE c.oid = 'private.admin_audit_logs'::regclass),
  'Admin audit table has RLS enabled'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'private' AND tablename = 'admin_users'
  ),
  'Admin grants table has no client RLS policies'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies
    WHERE schemaname = 'private' AND tablename = 'admin_audit_logs'
  ),
  'Admin audit table has no client RLS policies'
);
SELECT ok(
  (SELECT p.prosecdef FROM pg_catalog.pg_proc AS p
   WHERE p.oid = 'private.is_admin()'::regprocedure),
  'Admin helper is SECURITY DEFINER'
);
SELECT ok(
  (SELECT 'search_path=""' = ANY (p.proconfig)
   FROM pg_catalog.pg_proc AS p
   WHERE p.oid = 'private.is_admin()'::regprocedure),
  'Admin helper pins an empty search_path'
);
SELECT is(
  (SELECT r.rolname::text FROM pg_catalog.pg_proc AS p
   JOIN pg_catalog.pg_roles AS r ON r.oid = p.proowner
   WHERE p.oid = 'private.is_admin()'::regprocedure),
  'postgres',
  'Admin helper is owned by postgres'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('authenticated', 'private.is_admin()', 'EXECUTE'),
  'authenticated cannot call the private authorization helper directly'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'private.is_admin()', 'EXECUTE'),
  'anon cannot call the private authorization helper'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('service_role', 'private.is_admin()', 'EXECUTE'),
  'service_role has no helper EXECUTE grant'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS p
    CROSS JOIN LATERAL pg_catalog.aclexplode(
      COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
    ) AS acl
    WHERE p.oid = 'private.is_admin()'::regprocedure
      AND acl.grantee = 0
      AND acl.privilege_type = 'EXECUTE'
  ),
  'PUBLIC has no helper EXECUTE grant'
);
SELECT ok(NOT pg_catalog.has_schema_privilege('anon', 'private', 'USAGE'),
  'anon has no private schema usage');
SELECT ok(NOT pg_catalog.has_schema_privilege('authenticated', 'private', 'USAGE'),
  'authenticated has no private schema usage');
SELECT ok(NOT pg_catalog.has_schema_privilege('service_role', 'private', 'USAGE'),
  'service_role has no private schema usage');
SELECT ok(NOT pg_catalog.has_table_privilege('authenticated', 'private.admin_users', 'SELECT'),
  'authenticated cannot select Admin grants');
SELECT ok(NOT pg_catalog.has_table_privilege('authenticated', 'private.admin_audit_logs', 'SELECT'),
  'authenticated cannot select audit records');
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_catalog.pg_indexes
    WHERE schemaname = 'private'
      AND indexname = 'admin_users_one_active_grant_per_user_idx'
      AND indexdef ILIKE '%UNIQUE%WHERE (revoked_at IS NULL)%'
  ),
  'only one active grant per user is enforced by a partial unique index'
);

DO $fixture$
DECLARE
  v_normal constant uuid := '99500000-0000-4000-8000-000000000001';
  v_admin constant uuid := '99500000-0000-4000-8000-000000000002';
  v_revoked constant uuid := '99500000-0000-4000-8000-000000000003';
BEGIN
  IF EXISTS (
       SELECT 1 FROM auth.users
       WHERE id IN (
         v_normal, v_admin, v_revoked,
         '99500000-0000-4000-8000-000000000099'::uuid
       )
          OR email LIKE 'admin-foundation-v1-%@example.invalid'
     )
     OR EXISTS (
       SELECT 1 FROM public.profiles
       WHERE id IN (
         v_normal, v_admin, v_revoked,
         '99500000-0000-4000-8000-000000000099'::uuid
       )
     )
     OR EXISTS (
       SELECT 1 FROM private.admin_users
       WHERE user_id IN (v_normal, v_admin, v_revoked)
     ) THEN
    RAISE EXCEPTION 'Admin foundation fixture collision; no fixture rows were changed';
  END IF;

  INSERT INTO auth.users (
    id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data
  )
  VALUES
    (v_normal, 'authenticated', 'authenticated',
     'admin-foundation-v1-normal@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Foundation Normal","role":"customer","is_admin":true}'),
    (v_admin, 'authenticated', 'authenticated',
     'admin-foundation-v1-admin@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Foundation Admin","role":"customer"}'),
    (v_revoked, 'authenticated', 'authenticated',
     'admin-foundation-v1-revoked@example.invalid', '', pg_catalog.now(),
     '{"provider":"email","providers":["email"]}',
     '{"full_name":"Foundation Revoked","role":"technician"}');

  INSERT INTO private.admin_users (user_id)
  VALUES (v_admin);
  INSERT INTO private.admin_users (user_id, granted_at, revoked_at, revocation_reason)
  VALUES (v_revoked, pg_catalog.now() - interval '2 days', pg_catalog.now() - interval '1 day', 'fixture revoked');

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_normal AND role = 'customer'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = v_admin AND role = 'customer'
  ) THEN
    RAISE EXCEPTION 'Auth trigger did not create the expected customer fixture profiles';
  END IF;
END;
$fixture$;

SELECT ok(
  EXISTS (SELECT 1 FROM public.profiles
          WHERE id = '99500000-0000-4000-8000-000000000001'::uuid
            AND role = 'customer'),
  'normal user metadata cannot change the constrained customer role'
);
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99500000-0000-4000-8000-000000000001', true);
SELECT ok(NOT private.is_admin(), 'normal customer with is_admin metadata is not an Admin');
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99500000-0000-4000-8000-000000000002', true);
SELECT ok(private.is_admin(), 'active Admin membership grants database authorization');
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99500000-0000-4000-8000-000000000003', true);
SELECT ok(NOT private.is_admin(), 'revoked Admin is not authorized');
UPDATE private.admin_users
SET revoked_at = pg_catalog.clock_timestamp(), revocation_reason = 'revoked during test'
WHERE user_id = '99500000-0000-4000-8000-000000000002'::uuid
  AND revoked_at IS NULL;
SELECT ok(NOT private.is_admin(), 'revocation affects the next authorization check immediately');

CREATE FUNCTION public.admin_foundation_test_append_audit()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $test_function$
BEGIN
  IF NOT private.is_admin() THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Admin authorization required';
  END IF;

  INSERT INTO private.admin_audit_logs (actor_user_id, action_type)
  VALUES (auth.uid(), 'foundation_test_rpc');
END;
$test_function$;
ALTER FUNCTION public.admin_foundation_test_append_audit() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.admin_foundation_test_append_audit()
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.admin_foundation_test_append_audit()
  TO authenticated;

-- Regrant the revoked fixture solely to test the trusted RPC write path.
INSERT INTO private.admin_users (user_id)
VALUES ('99500000-0000-4000-8000-000000000003'::uuid);

SELECT throws_ok(
  $$INSERT INTO private.admin_users (user_id)
    VALUES ('99500000-0000-4000-8000-000000000003'::uuid)$$,
  '23505', NULL,
  'duplicate active Admin grant is rejected'
);
SELECT throws_ok(
  $$INSERT INTO private.admin_users (user_id)
    VALUES ('99500000-0000-4000-8000-000000000099'::uuid)$$,
  '23503', NULL,
  'unknown Auth user cannot receive an Admin grant'
);
SELECT throws_ok(
  $$UPDATE public.profiles SET role = 'admin'
    WHERE id = '99500000-0000-4000-8000-000000000001'::uuid$$,
  '23514', NULL,
  'profiles.role constraint does not allow Admin escalation'
);

SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99500000-0000-4000-8000-000000000001', true);
SELECT throws_ok($$SELECT public.admin_foundation_test_append_audit()$$, '42501', NULL,
  'trusted RPC denies a normal authenticated caller');
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99500000-0000-4000-8000-000000000003', true);
SELECT lives_ok($$SELECT public.admin_foundation_test_append_audit()$$,
  'postgres-owned SECURITY DEFINER RPC can append audit without exposing private schema');
SELECT throws_ok($$SELECT * FROM private.admin_users$$, '42501', NULL,
  'authenticated cannot directly read Admin grants');
SELECT throws_ok($$INSERT INTO private.admin_users (user_id)
    VALUES ('99500000-0000-4000-8000-000000000001'::uuid)$$, '42501', NULL,
  'authenticated cannot create an Admin grant');
SELECT throws_ok($$UPDATE private.admin_users SET revoked_at = pg_catalog.now()$$, '42501', NULL,
  'authenticated cannot revoke Admin grants');
SELECT throws_ok($$DELETE FROM private.admin_users$$, '42501', NULL,
  'authenticated cannot delete Admin grants');
SELECT throws_ok($$SELECT * FROM private.admin_audit_logs$$, '42501', NULL,
  'authenticated cannot directly read audit records');
SELECT throws_ok($$INSERT INTO private.admin_audit_logs (actor_user_id, action_type)
    VALUES ('99500000-0000-4000-8000-000000000002'::uuid, 'test')$$, '42501', NULL,
  'authenticated cannot directly insert audit records');
SELECT throws_ok($$UPDATE private.admin_audit_logs SET action_type = 'changed'$$, '42501', NULL,
  'authenticated cannot modify audit records');
SELECT throws_ok($$DELETE FROM private.admin_audit_logs$$, '42501', NULL,
  'authenticated cannot delete audit records');
RESET ROLE;

SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT * FROM private.admin_users$$, '42501', NULL,
  'anon cannot read Admin grants');
SELECT throws_ok($$INSERT INTO private.admin_users (user_id)
    VALUES ('99500000-0000-4000-8000-000000000001'::uuid)$$, '42501', NULL,
  'anon cannot create an Admin grant');
SELECT throws_ok($$UPDATE private.admin_users SET revoked_at = pg_catalog.now()$$, '42501', NULL,
  'anon cannot revoke Admin grants');
SELECT throws_ok($$DELETE FROM private.admin_users$$, '42501', NULL,
  'anon cannot delete Admin grants');
SELECT throws_ok($$SELECT * FROM private.admin_audit_logs$$, '42501', NULL,
  'anon cannot read audit records');
SELECT throws_ok($$INSERT INTO private.admin_audit_logs (actor_user_id, action_type)
    VALUES ('99500000-0000-4000-8000-000000000002'::uuid, 'test')$$, '42501', NULL,
  'anon cannot insert audit records');
SELECT throws_ok($$UPDATE private.admin_audit_logs SET action_type = 'changed'$$, '42501', NULL,
  'anon cannot modify audit records');
SELECT throws_ok($$DELETE FROM private.admin_audit_logs$$, '42501', NULL,
  'anon cannot delete audit records');
RESET ROLE;

SET LOCAL ROLE service_role;
SELECT throws_ok($$SELECT * FROM private.admin_users$$, '42501', NULL,
  'service_role cannot read Admin grants');
SELECT throws_ok($$SELECT * FROM private.admin_audit_logs$$, '42501', NULL,
  'service_role cannot read audit records');
RESET ROLE;

SELECT is(
  (SELECT pg_catalog.count(*)::integer FROM private.admin_audit_logs
   WHERE actor_user_id = '99500000-0000-4000-8000-000000000003'::uuid
     AND action_type = 'foundation_test_rpc'),
  1,
  'trusted owner can append an audit record with the intended fields'
);
SELECT throws_ok(
  $$INSERT INTO private.admin_audit_logs (actor_user_id, action_type, metadata)
    VALUES ('99500000-0000-4000-8000-000000000002'::uuid, 'bad_metadata', '[]'::jsonb)$$,
  '23514', NULL,
  'audit metadata must be an object'
);

SELECT * FROM finish();
ROLLBACK;
