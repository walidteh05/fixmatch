-- Draft only. Apply to the Local project only after review and approval.
-- This migration creates the Booking MVP schema and workflows.

BEGIN;

DO $preflight$
DECLARE
  v_findings text;
  v_auth_id_attnum smallint;
  v_updated_at_owner text;
  v_updated_at_definer boolean;
  v_updated_at_config text[];
  v_updated_at_source text;
  v_updated_at_oid oid;
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION
      'Preflight failed: expected current_user postgres; found %',
      current_user;
  END IF;

  IF pg_catalog.to_regclass('auth.users') IS NULL
     OR pg_catalog.to_regprocedure('auth.uid()') IS NULL THEN
    RAISE EXCEPTION
      'Preflight failed: Supabase Auth auth.users/auth.uid() is unavailable';
  END IF;

  IF pg_catalog.to_regprocedure('pg_catalog.gen_random_uuid()') IS NULL THEN
    RAISE EXCEPTION
      'Preflight failed: pg_catalog.gen_random_uuid() is unavailable';
  END IF;

  IF NOT pg_catalog.has_schema_privilege(current_user, 'public', 'CREATE')
     OR NOT pg_catalog.has_schema_privilege('authenticated', 'public', 'USAGE')
     OR NOT pg_catalog.has_table_privilege(
       current_user, 'auth.users', 'TRIGGER'
     ) THEN
    RAISE EXCEPTION
      'Preflight failed: required schema or Auth trigger privileges are unavailable';
  END IF;

  IF pg_catalog.to_regclass('public.profiles') IS NULL
     OR pg_catalog.to_regclass('public.service_categories') IS NULL
     OR pg_catalog.to_regclass('public.technician_profiles') IS NULL
     OR pg_catalog.to_regclass('public.technician_service_categories') IS NULL
     OR pg_catalog.to_regclass('public.addresses') IS NULL THEN
    RAISE EXCEPTION
      'Preflight failed: one or more Base Booking prerequisite tables are missing';
  END IF;

  SELECT a.attnum
    INTO v_auth_id_attnum
  FROM pg_catalog.pg_attribute a
  WHERE a.attrelid = 'auth.users'::regclass
    AND a.attname = 'id'
    AND a.attnum > 0
    AND NOT a.attisdropped
    AND a.attnotnull
    AND a.atttypid = 'uuid'::regtype;

  IF v_auth_id_attnum IS NULL
     OR NOT EXISTS (
       SELECT 1
       FROM pg_catalog.pg_index i
       WHERE i.indrelid = 'auth.users'::regclass
         AND i.indisunique
         AND i.indisvalid
         AND i.indislive
         AND i.indimmediate
         AND i.indpred IS NULL
         AND i.indnkeyatts = 1
         AND i.indkey[0] = v_auth_id_attnum
     ) THEN
    RAISE EXCEPTION
      'Preflight failed: auth.users.id must be a NOT NULL uuid with a valid unique key';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM (
      VALUES
        ('profiles', 'id', 'uuid', 'NO'),
        ('profiles', 'role', 'text', 'NO'),
        ('service_categories', 'id', 'uuid', 'NO'),
        ('service_categories', 'is_active', 'boolean', 'NO'),
        ('technician_profiles', 'profile_id', 'uuid', 'NO'),
        ('technician_profiles', 'status', 'text', 'NO'),
        ('technician_service_categories', 'technician_profile_id', 'uuid', 'NO'),
        ('technician_service_categories', 'category_id', 'uuid', 'NO'),
        ('addresses', 'id', 'uuid', 'NO'),
        ('addresses', 'user_id', 'uuid', 'NO'),
        ('addresses', 'label', 'text', 'NO'),
        ('addresses', 'recipient_name', 'text', 'NO'),
        ('addresses', 'phone', 'text', 'NO'),
        ('addresses', 'address_line', 'text', 'NO'),
        ('addresses', 'subdistrict', 'text', 'NO'),
        ('addresses', 'district', 'text', 'NO'),
        ('addresses', 'province', 'text', 'NO'),
        ('addresses', 'postal_code', 'text', 'NO'),
        ('addresses', 'additional_details', 'text', 'YES')
    ) AS expected(table_name, column_name, data_type, is_nullable)
    WHERE NOT EXISTS (
      SELECT 1
      FROM information_schema.columns actual
      WHERE actual.table_schema = 'public'
        AND actual.table_name = expected.table_name
        AND actual.column_name = expected.column_name
        AND actual.data_type = expected.data_type
        AND actual.is_nullable = expected.is_nullable
    )
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: expected Base columns are missing or have changed';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.technician_profiles'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[
        (
          SELECT a.attnum
          FROM pg_catalog.pg_attribute a
          WHERE a.attrelid = 'public.technician_profiles'::regclass
            AND a.attname = 'profile_id'
            AND a.attnum > 0
            AND NOT a.attisdropped
        )
      ]::smallint[]
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: technician_profiles.profile_id must be a primary key';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.profiles'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[
        (
          SELECT a.attnum
          FROM pg_catalog.pg_attribute a
          WHERE a.attrelid = 'public.profiles'::regclass
            AND a.attname = 'id'
            AND a.attnum > 0
            AND NOT a.attisdropped
        )
      ]::smallint[]
  ) OR NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.service_categories'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[
        (
          SELECT a.attnum
          FROM pg_catalog.pg_attribute a
          WHERE a.attrelid = 'public.service_categories'::regclass
            AND a.attname = 'id'
            AND a.attnum > 0
            AND NOT a.attisdropped
        )
      ]::smallint[]
  ) OR NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.addresses'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[
        (
          SELECT a.attnum
          FROM pg_catalog.pg_attribute a
          WHERE a.attrelid = 'public.addresses'::regclass
            AND a.attname = 'id'
            AND a.attnum > 0
            AND NOT a.attisdropped
        )
      ]::smallint[]
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: profiles.id, service_categories.id, and addresses.id must be primary keys';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.technician_service_categories'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[
        (
          SELECT a.attnum
          FROM pg_catalog.pg_attribute a
          WHERE a.attrelid = 'public.technician_service_categories'::regclass
            AND a.attname = 'technician_profile_id'
            AND a.attnum > 0
            AND NOT a.attisdropped
        ),
        (
          SELECT a.attnum
          FROM pg_catalog.pg_attribute a
          WHERE a.attrelid = 'public.technician_service_categories'::regclass
            AND a.attname = 'category_id'
            AND a.attnum > 0
            AND NOT a.attisdropped
        )
      ]::smallint[]
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: technician_service_categories must retain its composite primary key';
  END IF;

  IF pg_catalog.to_regclass('public.bookings') IS NOT NULL
     OR pg_catalog.to_regprocedure(
       'public.create_booking(uuid,uuid,uuid,timestamptz,text)'
     ) IS NOT NULL
     OR pg_catalog.to_regprocedure(
       'public.transition_booking(uuid,text,text)'
     ) IS NOT NULL
     OR pg_catalog.to_regprocedure(
       'public.get_booking_details(uuid)'
     ) IS NOT NULL
     OR pg_catalog.to_regprocedure(
       'public.booking_account_delete_redact()'
     ) IS NOT NULL
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public'
         AND c.relname = ANY (ARRAY[
           'bookings_customer_created_at_idx',
           'bookings_technician_status_scheduled_at_idx',
           'bookings_service_category_id_idx',
           'bookings_address_id_idx'
         ])
     )
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_trigger t
       WHERE t.tgrelid = 'auth.users'::regclass
         AND t.tgname = 'booking_account_delete_redact'
         AND NOT t.tgisinternal
     ) THEN
    RAISE EXCEPTION
      'Preflight failed: a Booking target relation, function, index, or trigger name already exists';
  END IF;

  SELECT
    pg_catalog.pg_get_userbyid(p.proowner),
    p.prosecdef,
    p.proconfig,
    p.prosrc,
    p.oid
  INTO
    v_updated_at_owner,
    v_updated_at_definer,
    v_updated_at_config,
    v_updated_at_source,
    v_updated_at_oid
  FROM pg_catalog.pg_proc p
  JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname = 'set_updated_at'
    AND p.pronargs = 0
    AND p.prorettype = 'trigger'::regtype;

  IF NOT FOUND
     OR v_updated_at_owner IS DISTINCT FROM 'postgres'
     OR v_updated_at_definer IS DISTINCT FROM false
     OR NOT (
       COALESCE(v_updated_at_config, ARRAY[]::text[])
       @> ARRAY['search_path=""']::text[]
     )
     OR pg_catalog.upper(
       pg_catalog.regexp_replace(
         COALESCE(v_updated_at_source, ''),
         '[[:space:]]+',
         '',
         'g'
       )
     ) IS DISTINCT FROM
       'BEGINNEW.UPDATED_AT:=PG_CATALOG.NOW();RETURNNEW;END;' THEN
    RAISE EXCEPTION
      'Preflight failed: public.set_updated_at() definition, owner, or security settings differ from the reviewed Base helper';
  END IF;

  IF pg_catalog.has_function_privilege('anon', v_updated_at_oid, 'EXECUTE')
     OR pg_catalog.has_function_privilege(
       'authenticated', v_updated_at_oid, 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'service_role', v_updated_at_oid, 'EXECUTE'
     )
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc p
       CROSS JOIN LATERAL pg_catalog.aclexplode(
         COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
       ) acl
       WHERE p.oid = v_updated_at_oid
         AND acl.grantee = 0::oid
         AND acl.privilege_type = 'EXECUTE'
     ) THEN
    RAISE EXCEPTION
      'Preflight failed: public.set_updated_at() must not be executable by client roles or PUBLIC';
  END IF;

  SELECT pg_catalog.string_agg(
    CASE
      WHEN r.oid IS NULL THEN
        pg_catalog.format('role %I is missing', expected.role_name)
      ELSE
        pg_catalog.format('role %I must not be SUPERUSER', expected.role_name)
    END,
    '; '
  )
  INTO v_findings
  FROM (VALUES ('anon'), ('authenticated'), ('service_role'))
    AS expected(role_name)
  LEFT JOIN pg_catalog.pg_roles r
    ON r.rolname::text = expected.role_name
  WHERE r.oid IS NULL
     OR r.rolsuper IS DISTINCT FROM false;

  IF v_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: API role requirements are not met: %',
      v_findings;
  END IF;

  WITH expected_roles(
    role_name, rolsuper, rolbypassrls, rolinherit, rolcanlogin
  ) AS (
    VALUES
      ('supabase_storage_admin', false, false, false, true),
      ('supabase_realtime_admin', false, false, false, false),
      ('authenticator', false, false, false, true)
  )
  SELECT pg_catalog.string_agg(
    CASE
      WHEN actual.oid IS NULL THEN
        pg_catalog.format('required role %I is missing', expected.role_name)
      ELSE
        pg_catalog.format(
          'role %I has unexpected attributes (SUPERUSER=%s, BYPASSRLS=%s, INHERIT=%s, LOGIN=%s)',
          expected.role_name,
          actual.rolsuper,
          actual.rolbypassrls,
          actual.rolinherit,
          actual.rolcanlogin
        )
    END,
    '; '
  )
  INTO v_findings
  FROM expected_roles expected
  LEFT JOIN pg_catalog.pg_roles actual
    ON actual.rolname::text = expected.role_name
  WHERE actual.oid IS NULL
     OR actual.rolsuper IS DISTINCT FROM expected.rolsuper
     OR actual.rolbypassrls IS DISTINCT FROM expected.rolbypassrls
     OR actual.rolinherit IS DISTINCT FROM expected.rolinherit
     OR actual.rolcanlogin IS DISTINCT FROM expected.rolcanlogin;

  IF v_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: Supabase internal role attributes differ from the expected Local topology: %',
      v_findings;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'pg_catalog.pg_auth_members'::regclass
      AND a.attname = 'inherit_option'
      AND NOT a.attisdropped
  ) OR NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_attribute a
    WHERE a.attrelid = 'pg_catalog.pg_auth_members'::regclass
      AND a.attname = 'set_option'
      AND NOT a.attisdropped
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: membership INHERIT/SET options cannot be verified';
  END IF;

  WITH expected_memberships(member_name, granted_name) AS (
    VALUES
      ('supabase_storage_admin', 'authenticator'),
      ('supabase_realtime_admin', 'anon'),
      ('supabase_realtime_admin', 'authenticated'),
      ('supabase_realtime_admin', 'service_role'),
      ('authenticator', 'anon'),
      ('authenticator', 'authenticated'),
      ('authenticator', 'service_role')
  ),
  actual_memberships AS (
    SELECT
      member_role.rolname::text AS member_name,
      granted_role.rolname::text AS granted_name,
      membership.admin_option,
      membership.inherit_option,
      membership.set_option
    FROM pg_catalog.pg_auth_members membership
    JOIN pg_catalog.pg_roles member_role
      ON member_role.oid = membership.member
    JOIN pg_catalog.pg_roles granted_role
      ON granted_role.oid = membership.roleid
    WHERE member_role.rolname::text IN (
      'supabase_storage_admin',
      'supabase_realtime_admin',
      'authenticator'
    )
  ),
  membership_findings AS (
    SELECT pg_catalog.format(
      'unexpected edge %I -> %I',
      actual.member_name,
      actual.granted_name
    ) AS finding
    FROM actual_memberships actual
    WHERE NOT EXISTS (
      SELECT 1
      FROM expected_memberships expected
      WHERE expected.member_name = actual.member_name
        AND expected.granted_name = actual.granted_name
    )

    UNION ALL

    SELECT pg_catalog.format(
      'missing edge %I -> %I',
      expected.member_name,
      expected.granted_name
    )
    FROM expected_memberships expected
    WHERE NOT EXISTS (
      SELECT 1
      FROM actual_memberships actual
      WHERE actual.member_name = expected.member_name
        AND actual.granted_name = expected.granted_name
    )

    UNION ALL

    SELECT pg_catalog.format(
      'edge %I -> %I has unexpected ADMIN/INHERIT/SET options %s/%s/%s',
      actual.member_name,
      actual.granted_name,
      actual.admin_option,
      actual.inherit_option,
      actual.set_option
    )
    FROM actual_memberships actual
    JOIN expected_memberships expected
      ON expected.member_name = actual.member_name
     AND expected.granted_name = actual.granted_name
    WHERE actual.admin_option IS DISTINCT FROM false
       OR actual.inherit_option IS DISTINCT FROM false
       OR actual.set_option IS DISTINCT FROM true
  )
  SELECT pg_catalog.string_agg(finding, '; ')
    INTO v_findings
  FROM membership_findings;

  IF v_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: Supabase internal role memberships differ from the expected Local topology: %',
      v_findings;
  END IF;

  SELECT pg_catalog.string_agg(r.rolname, ', ' ORDER BY r.rolname)
    INTO v_findings
  FROM pg_catalog.pg_roles r
  WHERE NOT r.rolsuper
    AND r.rolname NOT IN (
      'postgres',
      'anon',
      'authenticated',
      'service_role',
      'authenticator',
      'supabase_storage_admin',
      'supabase_realtime_admin'
    )
    AND (
      EXISTS (
        SELECT 1
        FROM pg_catalog.pg_roles api_role
        WHERE api_role.rolname IN ('anon', 'authenticated', 'service_role')
          AND pg_catalog.pg_has_role(
            r.oid, api_role.oid, 'MEMBER'
          )
      )
      OR pg_catalog.pg_has_role(
        r.oid,
        (SELECT owner_role.oid
         FROM pg_catalog.pg_roles owner_role
         WHERE owner_role.rolname = 'postgres'),
        'MEMBER'
      )
    );

  IF v_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: custom roles can inherit or assume API/owner roles: %',
      v_findings;
  END IF;

  SELECT pg_catalog.string_agg(
    pg_catalog.format(
      '%s default %s privilege %s to %s',
      COALESCE(n.nspname, '<global>'),
      CASE d.defaclobjtype WHEN 'r' THEN 'table' ELSE 'function' END,
      acl.privilege_type,
      COALESCE(grantee.rolname, 'PUBLIC')
    ),
    '; '
  )
  INTO v_findings
  FROM pg_catalog.pg_default_acl d
  LEFT JOIN pg_catalog.pg_namespace n
    ON n.oid = d.defaclnamespace
  CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) acl
  LEFT JOIN pg_catalog.pg_roles grantee
    ON grantee.oid = acl.grantee
  WHERE d.defaclrole = 'postgres'::regrole
    AND d.defaclnamespace IN (0::oid, 'public'::regnamespace)
    AND d.defaclobjtype IN ('r', 'f')
    AND (
      acl.grantee = 0::oid
      OR COALESCE(grantee.rolname, '') NOT IN (
        'postgres', 'anon', 'authenticated', 'service_role'
      )
    );

  IF v_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: PUBLIC or custom roles have default privileges on new public objects: %',
      v_findings;
  END IF;
END;
$preflight$;

CREATE TABLE public.bookings (
  id uuid NOT NULL DEFAULT pg_catalog.gen_random_uuid(),
  customer_profile_id uuid,
  technician_profile_id uuid,
  service_category_id uuid NOT NULL,
  address_id uuid,

  address_label_snapshot text,
  address_recipient_name_snapshot text,
  address_phone_snapshot text,
  address_line_snapshot text,
  address_subdistrict_snapshot text,
  address_district_snapshot text,
  address_province_snapshot text,
  address_postal_code_snapshot text,
  address_additional_details_snapshot text,
  pii_redacted_at timestamp with time zone,

  scheduled_at timestamp with time zone NOT NULL,
  problem_description text,
  status text NOT NULL DEFAULT 'pending',
  rejection_reason_code text,
  rejection_reason_detail text,
  cancellation_reason_code text,
  cancellation_reason_detail text,

  accepted_at timestamp with time zone,
  rejected_at timestamp with time zone,
  cancelled_at timestamp with time zone,
  started_at timestamp with time zone,
  completed_at timestamp with time zone,

  status_updated_at timestamp with time zone
    NOT NULL DEFAULT pg_catalog.now(),
  created_at timestamp with time zone
    NOT NULL DEFAULT pg_catalog.now(),
  updated_at timestamp with time zone
    NOT NULL DEFAULT pg_catalog.now(),

  CONSTRAINT bookings_pkey PRIMARY KEY (id),
  CONSTRAINT bookings_customer_profile_id_fkey
    FOREIGN KEY (customer_profile_id)
    REFERENCES public.profiles(id) ON DELETE SET NULL,
  CONSTRAINT bookings_technician_profile_id_fkey
    FOREIGN KEY (technician_profile_id)
    REFERENCES public.technician_profiles(profile_id) ON DELETE RESTRICT,
  CONSTRAINT bookings_service_category_id_fkey
    FOREIGN KEY (service_category_id)
    REFERENCES public.service_categories(id) ON DELETE RESTRICT,
  CONSTRAINT bookings_address_id_fkey
    FOREIGN KEY (address_id)
    REFERENCES public.addresses(id) ON DELETE SET NULL,

  CONSTRAINT bookings_status_check CHECK (
    status IN (
      'pending', 'accepted', 'rejected', 'cancelled',
      'in_progress', 'completed'
    )
  ),
  CONSTRAINT bookings_timestamp_state_check CHECK (
    CASE status
      WHEN 'pending' THEN accepted_at IS NULL
      WHEN 'accepted' THEN accepted_at IS NOT NULL
      WHEN 'rejected' THEN accepted_at IS NULL
      WHEN 'cancelled' THEN true
      WHEN 'in_progress' THEN accepted_at IS NOT NULL
      WHEN 'completed' THEN accepted_at IS NOT NULL
      ELSE false
    END
  ),
  CONSTRAINT bookings_rejected_at_check CHECK (
    (status = 'rejected') = (rejected_at IS NOT NULL)
  ),
  CONSTRAINT bookings_cancelled_at_check CHECK (
    (status = 'cancelled') = (cancelled_at IS NOT NULL)
  ),
  CONSTRAINT bookings_started_at_check CHECK (
    (status IN ('in_progress', 'completed')) = (started_at IS NOT NULL)
  ),
  CONSTRAINT bookings_completed_at_check CHECK (
    (status = 'completed') = (completed_at IS NOT NULL)
  ),
  CONSTRAINT bookings_timestamp_order_check CHECK (
    status_updated_at >= created_at
    AND (accepted_at IS NULL OR accepted_at >= created_at)
    AND (rejected_at IS NULL OR rejected_at >= created_at)
    AND (cancelled_at IS NULL OR cancelled_at >= created_at)
    AND (started_at IS NULL OR started_at >= created_at)
    AND (completed_at IS NULL OR completed_at >= created_at)
    AND (
      started_at IS NULL OR accepted_at IS NULL
      OR started_at >= accepted_at
    )
    AND (
      completed_at IS NULL OR started_at IS NULL
      OR completed_at >= started_at
    )
  ),
  CONSTRAINT bookings_rejection_reason_check CHECK (
    CASE
      WHEN status = 'rejected' THEN
        rejection_reason_code IS NOT NULL
        AND rejection_reason_code IN (
          'unavailable', 'not_qualified', 'outside_service_area', 'other'
        )
        AND (
          rejection_reason_detail IS NULL
          OR pg_catalog.char_length(pg_catalog.btrim(rejection_reason_detail)) BETWEEN 1 AND 1000
        )
      ELSE
        rejection_reason_code IS NULL
        AND rejection_reason_detail IS NULL
    END
  ),
  CONSTRAINT bookings_cancellation_reason_check CHECK (
    CASE
      WHEN status = 'cancelled' THEN
        cancellation_reason_code IS NOT NULL
        AND cancellation_reason_code IN (
          'customer_request', 'account_deleted', 'other'
        )
        AND (
          cancellation_reason_detail IS NULL
          OR pg_catalog.char_length(pg_catalog.btrim(cancellation_reason_detail)) BETWEEN 1 AND 1000
        )
      ELSE
        cancellation_reason_code IS NULL
        AND cancellation_reason_detail IS NULL
    END
  ),
  CONSTRAINT bookings_pii_state_check CHECK (
    (
      pii_redacted_at IS NULL
      AND customer_profile_id IS NOT NULL
      AND technician_profile_id IS NOT NULL
      AND customer_profile_id <> technician_profile_id
      AND problem_description IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(problem_description)) BETWEEN 1 AND 4000
      AND address_label_snapshot IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(address_label_snapshot)) BETWEEN 1 AND 50
      AND address_recipient_name_snapshot IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(address_recipient_name_snapshot)) BETWEEN 1 AND 150
      AND address_phone_snapshot IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(address_phone_snapshot)) BETWEEN 1 AND 30
      AND address_line_snapshot IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(address_line_snapshot)) BETWEEN 1 AND 300
      AND address_subdistrict_snapshot IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(address_subdistrict_snapshot)) BETWEEN 1 AND 150
      AND address_district_snapshot IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(address_district_snapshot)) BETWEEN 1 AND 150
      AND address_province_snapshot IS NOT NULL
      AND pg_catalog.char_length(pg_catalog.btrim(address_province_snapshot)) BETWEEN 1 AND 150
      AND address_postal_code_snapshot IS NOT NULL
      AND address_postal_code_snapshot ~ '^[0-9]{5}$'
      AND (
        address_additional_details_snapshot IS NULL
        OR pg_catalog.char_length(address_additional_details_snapshot) <= 500
      )
    )
    OR
    (
      pii_redacted_at IS NOT NULL
      AND (customer_profile_id IS NULL OR technician_profile_id IS NULL)
      AND address_id IS NULL
      AND problem_description IS NULL
      AND rejection_reason_detail IS NULL
      AND cancellation_reason_detail IS NULL
      AND address_label_snapshot IS NULL
      AND address_recipient_name_snapshot IS NULL
      AND address_phone_snapshot IS NULL
      AND address_line_snapshot IS NULL
      AND address_subdistrict_snapshot IS NULL
      AND address_district_snapshot IS NULL
      AND address_province_snapshot IS NULL
      AND address_postal_code_snapshot IS NULL
      AND address_additional_details_snapshot IS NULL
    )
  )
);

CREATE INDEX bookings_customer_created_at_idx
  ON public.bookings (customer_profile_id, created_at DESC);
CREATE INDEX bookings_technician_status_scheduled_at_idx
  ON public.bookings (technician_profile_id, status, scheduled_at);
CREATE INDEX bookings_service_category_id_idx
  ON public.bookings (service_category_id);
CREATE INDEX bookings_address_id_idx
  ON public.bookings (address_id);

ALTER TABLE public.bookings ENABLE ROW LEVEL SECURITY;

CREATE POLICY bookings_select_participants
  ON public.bookings
  FOR SELECT
  TO authenticated
  USING (
    customer_profile_id = (SELECT auth.uid())
    OR technician_profile_id = (SELECT auth.uid())
  );

CREATE TRIGGER bookings_set_updated_at
  BEFORE UPDATE ON public.bookings
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

REVOKE ALL ON TABLE public.bookings
  FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT (
  id,
  customer_profile_id,
  technician_profile_id,
  service_category_id,
  scheduled_at,
  status,
  accepted_at,
  rejected_at,
  cancelled_at,
  started_at,
  completed_at,
  status_updated_at,
  created_at,
  updated_at
) ON TABLE public.bookings TO authenticated;

CREATE FUNCTION public.create_booking(
  p_technician_profile_id uuid,
  p_service_category_id uuid,
  p_address_id uuid,
  p_scheduled_at timestamp with time zone,
  p_problem_description text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_customer_id uuid := auth.uid();
  v_locked_count integer;
  v_customer_role text;
  v_technician_role text;
  v_technician_status text;
  v_category_active boolean;
  v_address_user_id uuid;
  v_booking_id uuid;
BEGIN
  IF v_customer_id IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Authentication is required';
  END IF;

  IF p_technician_profile_id IS NULL
     OR p_service_category_id IS NULL
     OR p_address_id IS NULL
     OR p_scheduled_at IS NULL
     OR p_problem_description IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Required booking input is missing';
  END IF;

  IF pg_catalog.char_length(pg_catalog.btrim(p_problem_description)) NOT BETWEEN 1 AND 4000 THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Problem description must be 1 to 4000 characters';
  END IF;

  PERFORM p.id
  FROM public.profiles p
  WHERE p.id IN (v_customer_id, p_technician_profile_id)
  ORDER BY p.id
  FOR SHARE;
  GET DIAGNOSTICS v_locked_count = ROW_COUNT;

  IF v_locked_count <> 2
     AND NOT (p_technician_profile_id = v_customer_id AND v_locked_count = 1) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23503',
      MESSAGE = 'Customer or technician profile is unavailable';
  END IF;

  SELECT p.role
    INTO v_customer_role
  FROM public.profiles p
  WHERE p.id = v_customer_id;

  SELECT p.role
    INTO v_technician_role
  FROM public.profiles p
  WHERE p.id = p_technician_profile_id;

  IF v_customer_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Only customer profiles may create bookings';
  END IF;

  IF p_technician_profile_id = v_customer_id THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Self-booking is not allowed';
  END IF;

  IF v_technician_role IS DISTINCT FROM 'technician' THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Selected profile is not a technician';
  END IF;

  SELECT tp.status
    INTO v_technician_status
  FROM public.technician_profiles tp
  WHERE tp.profile_id = p_technician_profile_id
  FOR SHARE;

  IF NOT FOUND OR v_technician_status IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Selected technician is not approved';
  END IF;

  SELECT c.is_active
    INTO v_category_active
  FROM public.service_categories c
  WHERE c.id = p_service_category_id
  FOR SHARE;

  IF NOT FOUND OR v_category_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Selected service category is unavailable';
  END IF;

  PERFORM link.category_id
  FROM public.technician_service_categories link
  WHERE link.technician_profile_id = p_technician_profile_id
    AND link.category_id = p_service_category_id
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Technician does not offer the selected service category';
  END IF;

  SELECT a.user_id
    INTO v_address_user_id
  FROM public.addresses a
  WHERE a.id = p_address_id
  FOR SHARE;

  IF NOT FOUND OR v_address_user_id IS DISTINCT FROM v_customer_id THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Selected address is unavailable';
  END IF;

  IF p_scheduled_at <= pg_catalog.clock_timestamp() THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Scheduled time must be in the future';
  END IF;

  INSERT INTO public.bookings (
    customer_profile_id,
    technician_profile_id,
    service_category_id,
    address_id,
    address_label_snapshot,
    address_recipient_name_snapshot,
    address_phone_snapshot,
    address_line_snapshot,
    address_subdistrict_snapshot,
    address_district_snapshot,
    address_province_snapshot,
    address_postal_code_snapshot,
    address_additional_details_snapshot,
    scheduled_at,
    problem_description
  )
  SELECT
    v_customer_id,
    p_technician_profile_id,
    p_service_category_id,
    a.id,
    a.label,
    a.recipient_name,
    a.phone,
    a.address_line,
    a.subdistrict,
    a.district,
    a.province,
    a.postal_code,
    a.additional_details,
    p_scheduled_at,
    pg_catalog.btrim(p_problem_description)
  FROM public.addresses a
  WHERE a.id = p_address_id
    AND a.user_id = v_customer_id
    AND p_scheduled_at > pg_catalog.clock_timestamp()
  RETURNING id INTO v_booking_id;

  IF v_booking_id IS NULL THEN
    IF p_scheduled_at <= pg_catalog.clock_timestamp() THEN
      RAISE EXCEPTION USING
        ERRCODE = '22023',
        MESSAGE = 'Scheduled time must be in the future';
    END IF;

    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Selected address is unavailable';
  END IF;

  RETURN v_booking_id;
END;
$function$;

CREATE FUNCTION public.transition_booking(
  p_booking_id uuid,
  p_target_status text,
  p_reason_code text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_initial_customer_id uuid;
  v_initial_technician_id uuid;
  v_locked_count integer;
  v_actor_role text;
  v_booking public.bookings%ROWTYPE;
  v_now timestamp with time zone;
  v_result_booking_id uuid;
  v_result_status text;
  v_result_status_updated_at timestamp with time zone;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Authentication is required';
  END IF;

  IF p_booking_id IS NULL OR p_target_status IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Booking and target status are required';
  END IF;

  SELECT b.customer_profile_id, b.technician_profile_id
    INTO v_initial_customer_id, v_initial_technician_id
  FROM public.bookings b
  WHERE b.id = p_booking_id
    AND (
      b.customer_profile_id = v_user_id
      OR b.technician_profile_id = v_user_id
    );

  IF NOT FOUND
     OR v_initial_customer_id IS NULL
     OR v_initial_technician_id IS NULL
     OR v_initial_customer_id = v_initial_technician_id THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking is unavailable for this caller';
  END IF;

  PERFORM p.id
  FROM public.profiles p
  WHERE p.id IN (v_initial_customer_id, v_initial_technician_id)
  ORDER BY p.id
  FOR SHARE;
  GET DIAGNOSTICS v_locked_count = ROW_COUNT;

  IF v_locked_count <> 2 THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking is unavailable for this caller';
  END IF;

  PERFORM tp.profile_id
  FROM public.technician_profiles tp
  WHERE tp.profile_id = v_initial_technician_id
  FOR SHARE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking is unavailable for this caller';
  END IF;

  SELECT b.*
    INTO v_booking
  FROM public.bookings b
  WHERE b.id = p_booking_id
    AND b.customer_profile_id = v_initial_customer_id
    AND b.technician_profile_id = v_initial_technician_id
    AND (
      b.customer_profile_id = v_user_id
      OR b.technician_profile_id = v_user_id
    )
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking is unavailable for this caller';
  END IF;

  v_now := GREATEST(
    pg_catalog.clock_timestamp(),
    v_booking.created_at,
    v_booking.status_updated_at,
    COALESCE(v_booking.accepted_at, v_booking.created_at),
    COALESCE(v_booking.started_at, v_booking.created_at)
  );

  SELECT p.role
    INTO v_actor_role
  FROM public.profiles p
  WHERE p.id = v_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking is unavailable for this caller';
  END IF;

  IF p_target_status = 'accepted' THEN
    IF v_booking.status <> 'pending'
       OR v_user_id <> v_booking.technician_profile_id
       OR v_actor_role <> 'technician'
       OR p_reason_code IS NOT NULL THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = 'This status transition is not permitted';
    END IF;
  ELSIF p_target_status = 'rejected' THEN
    IF v_booking.status <> 'pending'
       OR v_user_id <> v_booking.technician_profile_id
       OR v_actor_role <> 'technician'
       OR p_reason_code IS NULL
       OR p_reason_code NOT IN (
         'unavailable', 'not_qualified', 'outside_service_area', 'other'
       ) THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = 'This status transition or reason code is not permitted';
    END IF;
  ELSIF p_target_status = 'cancelled' THEN
    IF v_booking.status NOT IN ('pending', 'accepted')
       OR v_user_id <> v_booking.customer_profile_id
       OR v_actor_role <> 'customer'
       OR p_reason_code IS NULL
       OR p_reason_code NOT IN ('customer_request', 'other') THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = 'This status transition or reason code is not permitted';
    END IF;
  ELSIF p_target_status = 'in_progress' THEN
    IF v_booking.status <> 'accepted'
       OR v_user_id <> v_booking.technician_profile_id
       OR v_actor_role <> 'technician'
       OR p_reason_code IS NOT NULL THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = 'This status transition is not permitted';
    END IF;
  ELSIF p_target_status = 'completed' THEN
    IF v_booking.status <> 'in_progress'
       OR v_user_id <> v_booking.technician_profile_id
       OR v_actor_role <> 'technician'
       OR p_reason_code IS NOT NULL THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = 'This status transition is not permitted';
    END IF;
  ELSE
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Unsupported target status';
  END IF;

  UPDATE public.bookings b
  SET
    status = p_target_status,
    rejection_reason_code = CASE
      WHEN p_target_status = 'rejected' THEN p_reason_code
      ELSE NULL
    END,
    rejection_reason_detail = NULL,
    cancellation_reason_code = CASE
      WHEN p_target_status = 'cancelled' THEN p_reason_code
      ELSE NULL
    END,
    cancellation_reason_detail = NULL,
    accepted_at = CASE
      WHEN p_target_status = 'accepted' THEN v_now
      ELSE b.accepted_at
    END,
    rejected_at = CASE
      WHEN p_target_status = 'rejected' THEN v_now
      ELSE b.rejected_at
    END,
    cancelled_at = CASE
      WHEN p_target_status = 'cancelled' THEN v_now
      ELSE b.cancelled_at
    END,
    started_at = CASE
      WHEN p_target_status = 'in_progress' THEN v_now
      ELSE b.started_at
    END,
    completed_at = CASE
      WHEN p_target_status = 'completed' THEN v_now
      ELSE b.completed_at
    END,
    status_updated_at = v_now
  WHERE b.id = p_booking_id
  RETURNING b.id, b.status, b.status_updated_at
    INTO v_result_booking_id, v_result_status, v_result_status_updated_at;

  RETURN pg_catalog.jsonb_build_object(
    'booking_id', v_result_booking_id,
    'status', v_result_status,
    'status_updated_at', v_result_status_updated_at
  );
END;
$function$;

CREATE FUNCTION public.get_booking_details(p_booking_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_booking public.bookings%ROWTYPE;
  v_actor_role text;
  v_result jsonb;
BEGIN
  IF v_user_id IS NULL OR p_booking_id IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking is unavailable for this caller';
  END IF;

  SELECT b.*
    INTO v_booking
  FROM public.bookings b
  WHERE b.id = p_booking_id
    AND (
      b.customer_profile_id = v_user_id
      OR b.technician_profile_id = v_user_id
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking is unavailable for this caller';
  END IF;

  SELECT p.role
    INTO v_actor_role
  FROM public.profiles p
  WHERE p.id = v_user_id;

  IF v_user_id = v_booking.customer_profile_id
     AND v_actor_role = 'customer' THEN
    RETURN pg_catalog.jsonb_build_object(
      'booking_id', v_booking.id,
      'service_category_id', v_booking.service_category_id,
      'scheduled_at', v_booking.scheduled_at,
      'problem_description', v_booking.problem_description,
      'status', v_booking.status,
      'rejection_reason_code', v_booking.rejection_reason_code,
      'rejection_reason_detail', v_booking.rejection_reason_detail,
      'cancellation_reason_code', v_booking.cancellation_reason_code,
      'cancellation_reason_detail', v_booking.cancellation_reason_detail,
      'accepted_at', v_booking.accepted_at,
      'rejected_at', v_booking.rejected_at,
      'cancelled_at', v_booking.cancelled_at,
      'started_at', v_booking.started_at,
      'completed_at', v_booking.completed_at,
      'status_updated_at', v_booking.status_updated_at,
      'address', pg_catalog.jsonb_build_object(
        'label', v_booking.address_label_snapshot,
        'recipient_name', v_booking.address_recipient_name_snapshot,
        'phone', v_booking.address_phone_snapshot,
        'address_line', v_booking.address_line_snapshot,
        'subdistrict', v_booking.address_subdistrict_snapshot,
        'district', v_booking.address_district_snapshot,
        'province', v_booking.address_province_snapshot,
        'postal_code', v_booking.address_postal_code_snapshot,
        'additional_details', v_booking.address_additional_details_snapshot
      )
    );
  END IF;

  IF v_user_id = v_booking.technician_profile_id
     AND v_actor_role = 'technician' THEN
    v_result := pg_catalog.jsonb_build_object(
      'booking_id', v_booking.id,
      'service_category_id', v_booking.service_category_id,
      'scheduled_at', v_booking.scheduled_at,
      'problem_description', v_booking.problem_description,
      'status', v_booking.status,
      'rejection_reason_code', v_booking.rejection_reason_code,
      'cancellation_reason_code', v_booking.cancellation_reason_code,
      'accepted_at', v_booking.accepted_at,
      'rejected_at', v_booking.rejected_at,
      'cancelled_at', v_booking.cancelled_at,
      'started_at', v_booking.started_at,
      'completed_at', v_booking.completed_at,
      'status_updated_at', v_booking.status_updated_at
    );

    IF v_booking.status IN ('accepted', 'in_progress', 'completed')
       AND v_booking.pii_redacted_at IS NULL THEN
      v_result := v_result || pg_catalog.jsonb_build_object(
        'address', pg_catalog.jsonb_build_object(
          'label', v_booking.address_label_snapshot,
          'recipient_name', v_booking.address_recipient_name_snapshot,
          'phone', v_booking.address_phone_snapshot,
          'address_line', v_booking.address_line_snapshot,
          'subdistrict', v_booking.address_subdistrict_snapshot,
          'district', v_booking.address_district_snapshot,
          'province', v_booking.address_province_snapshot,
          'postal_code', v_booking.address_postal_code_snapshot,
          'additional_details', v_booking.address_additional_details_snapshot
        )
      );
    ELSE
      v_result := v_result || pg_catalog.jsonb_build_object('address', NULL);
    END IF;

    RETURN v_result;
  END IF;

  RAISE EXCEPTION USING
    ERRCODE = '42501',
    MESSAGE = 'Booking is unavailable for this caller';
END;
$function$;

CREATE FUNCTION public.booking_account_delete_redact()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_now timestamp with time zone;
BEGIN
  PERFORM p.id
  FROM public.profiles p
  WHERE p.id = OLD.id
  FOR UPDATE;

  PERFORM tp.profile_id
  FROM public.technician_profiles tp
  WHERE tp.profile_id = OLD.id
  FOR UPDATE;

  PERFORM b.id
  FROM public.bookings b
  WHERE b.customer_profile_id = OLD.id
     OR b.technician_profile_id = OLD.id
  ORDER BY b.id
  FOR UPDATE;

  IF EXISTS (
    SELECT 1
    FROM public.bookings b
    WHERE (b.customer_profile_id = OLD.id
       OR b.technician_profile_id = OLD.id)
      AND b.status = 'in_progress'
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Account deletion is blocked by an in-progress booking';
  END IF;

  v_now := pg_catalog.clock_timestamp();

  UPDATE public.bookings b
  SET
    status = CASE
      WHEN b.status IN ('pending', 'accepted') THEN 'cancelled'
      ELSE b.status
    END,
    cancellation_reason_code = CASE
      WHEN b.status IN ('pending', 'accepted') THEN 'account_deleted'
      ELSE b.cancellation_reason_code
    END,
    cancellation_reason_detail = NULL,
    rejection_reason_detail = NULL,
    cancelled_at = CASE
      WHEN b.status IN ('pending', 'accepted')
        THEN GREATEST(
          v_now,
          b.created_at,
          b.status_updated_at,
          COALESCE(b.accepted_at, b.created_at)
        )
      ELSE b.cancelled_at
    END,
    status_updated_at = CASE
      WHEN b.status IN ('pending', 'accepted')
        THEN GREATEST(
          v_now,
          b.created_at,
          b.status_updated_at,
          COALESCE(b.accepted_at, b.created_at)
        )
      ELSE b.status_updated_at
    END,
    customer_profile_id = CASE
      WHEN b.customer_profile_id = OLD.id THEN NULL
      ELSE b.customer_profile_id
    END,
    technician_profile_id = CASE
      WHEN b.technician_profile_id = OLD.id THEN NULL
      ELSE b.technician_profile_id
    END,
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
    pii_redacted_at = COALESCE(
      b.pii_redacted_at,
      GREATEST(
        v_now,
        b.created_at,
        b.status_updated_at,
        COALESCE(b.accepted_at, b.created_at),
        COALESCE(b.rejected_at, b.created_at),
        COALESCE(b.cancelled_at, b.created_at),
        COALESCE(b.started_at, b.created_at),
        COALESCE(b.completed_at, b.created_at)
      )
    )
  WHERE b.customer_profile_id = OLD.id
     OR b.technician_profile_id = OLD.id;

  RETURN OLD;
END;
$function$;

CREATE TRIGGER booking_account_delete_redact
  BEFORE DELETE ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.booking_account_delete_redact();

ALTER FUNCTION public.create_booking(
  uuid, uuid, uuid, timestamp with time zone, text
) OWNER TO postgres;
ALTER FUNCTION public.transition_booking(uuid, text, text)
  OWNER TO postgres;
ALTER FUNCTION public.get_booking_details(uuid)
  OWNER TO postgres;
ALTER FUNCTION public.booking_account_delete_redact()
  OWNER TO postgres;

REVOKE ALL ON FUNCTION public.create_booking(
  uuid, uuid, uuid, timestamp with time zone, text
) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.transition_booking(uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.get_booking_details(uuid)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.booking_account_delete_redact()
  FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.create_booking(
  uuid, uuid, uuid, timestamp with time zone, text
) TO authenticated;
GRANT EXECUTE ON FUNCTION public.transition_booking(uuid, text, text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_booking_details(uuid)
  TO authenticated;

COMMIT;
