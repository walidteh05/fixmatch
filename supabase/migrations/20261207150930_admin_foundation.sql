BEGIN;

CREATE SCHEMA private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA private
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE private.admin_users (
  grant_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id uuid NOT NULL
    REFERENCES auth.users(id) ON DELETE CASCADE,
  granted_at timestamp with time zone NOT NULL DEFAULT pg_catalog.now(),
  revoked_at timestamp with time zone,
  revocation_reason text,
  CONSTRAINT admin_users_revocation_time_check
    CHECK (revoked_at IS NULL OR revoked_at >= granted_at),
  CONSTRAINT admin_users_revocation_reason_check
    CHECK (revocation_reason IS NULL OR pg_catalog.btrim(revocation_reason) <> '')
);

CREATE UNIQUE INDEX admin_users_one_active_grant_per_user_idx
  ON private.admin_users (user_id)
  WHERE revoked_at IS NULL;
CREATE INDEX admin_users_user_id_idx
  ON private.admin_users (user_id);

COMMENT ON TABLE private.admin_users IS
  'Project Owner controlled Admin grants. Never writable by application clients.';
COMMENT ON COLUMN private.admin_users.revoked_at IS
  'A non-NULL value revokes this grant immediately for subsequent authorization checks.';

CREATE FUNCTION private.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  SELECT auth.uid() IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM private.admin_users AS admin_user
      WHERE admin_user.user_id = auth.uid()
        AND admin_user.revoked_at IS NULL
    );
$function$;

ALTER FUNCTION private.is_admin() OWNER TO postgres;
REVOKE ALL ON FUNCTION private.is_admin()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE private.admin_audit_logs (
  audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  actor_user_id uuid NOT NULL,
  action_type text NOT NULL,
  booking_id uuid,
  reason_code text,
  reason text,
  previous_technician_profile_id uuid,
  new_technician_profile_id uuid,
  previous_booking_status text,
  new_booking_status text,
  occurred_at timestamp with time zone NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  CONSTRAINT admin_audit_action_type_check
    CHECK (pg_catalog.btrim(action_type) <> ''),
  CONSTRAINT admin_audit_reason_check
    CHECK (
      (reason_code IS NULL OR pg_catalog.btrim(reason_code) <> '')
      AND (reason IS NULL OR pg_catalog.btrim(reason) <> '')
    ),
  CONSTRAINT admin_audit_metadata_object_check
    CHECK (pg_catalog.jsonb_typeof(metadata) = 'object')
);

CREATE INDEX admin_audit_logs_booking_id_occurred_at_idx
  ON private.admin_audit_logs (booking_id, occurred_at DESC)
  WHERE booking_id IS NOT NULL;
CREATE INDEX admin_audit_logs_actor_occurred_at_idx
  ON private.admin_audit_logs (actor_user_id, occurred_at DESC);

COMMENT ON TABLE private.admin_audit_logs IS
  'Append-only application audit trail for future Admin operations; do not store customer PII in metadata.';
COMMENT ON COLUMN private.admin_audit_logs.booking_id IS
  'Historical identifier without a foreign key so later booking deletion cannot erase or block the audit trail.';
COMMENT ON COLUMN private.admin_audit_logs.actor_user_id IS
  'Auth user UUID captured without a foreign key so account deletion preserves historical attribution.';

ALTER TABLE private.admin_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.admin_audit_logs ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE private.admin_users, private.admin_audit_logs
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA private
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA private
  FROM PUBLIC, anon, authenticated, service_role;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA private
  REVOKE ALL ON TABLES FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA private
  REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated, service_role;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA private
  REVOKE ALL ON FUNCTIONS FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
