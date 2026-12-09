-- DRAFT ONLY: Base tables used by the future Booking/Jobs schema.
-- Do not apply until this draft has been reviewed and tested on disposable Local.
-- This migration does not create bookings, technician_documents, or technician_portfolio.

BEGIN;

DO $preflight$
DECLARE
  v_auth_id_attnum smallint;
  v_auth_id_type text;
  v_custom_acl_findings text;
  v_public_select_findings text;
  v_api_membership_findings text;
  v_api_role_findings text;
  v_internal_role_findings text;
  v_internal_membership_findings text;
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
     OR NOT pg_catalog.has_table_privilege(
       current_user, 'auth.users', 'REFERENCES'
     )
     OR NOT pg_catalog.has_table_privilege(
       current_user, 'auth.users', 'TRIGGER'
     ) THEN
    RAISE EXCEPTION
      'Preflight failed: postgres lacks required public/Auth privileges';
  END IF;

  SELECT pg_catalog.string_agg(
    CASE
      WHEN actual.oid IS NULL THEN
        pg_catalog.format('role %I is missing', expected.role_name)
      ELSE
        pg_catalog.format('role %I must not be SUPERUSER', expected.role_name)
    END,
    '; '
  )
  INTO v_api_role_findings
  FROM (VALUES ('anon'), ('authenticated'), ('service_role'))
    AS expected(role_name)
  LEFT JOIN pg_catalog.pg_roles actual
    ON actual.rolname::text = expected.role_name
  WHERE actual.oid IS NULL
     OR actual.rolsuper IS DISTINCT FROM false;

  IF v_api_role_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: API roles must exist and must not be SUPERUSER: %',
      v_api_role_findings;
  END IF;

  SELECT a.attnum, pg_catalog.format_type(a.atttypid, a.atttypmod)
    INTO v_auth_id_attnum, v_auth_id_type
  FROM pg_catalog.pg_attribute a
  WHERE a.attrelid = pg_catalog.to_regclass('auth.users')
    AND a.attname = 'id'
    AND a.attnum > 0
    AND NOT a.attisdropped
    AND a.attnotnull;

  IF v_auth_id_type IS DISTINCT FROM 'uuid' THEN
    RAISE EXCEPTION
      'Preflight failed: auth.users.id must be NOT NULL uuid; found %',
      v_auth_id_type;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_index i
    WHERE i.indrelid = pg_catalog.to_regclass('auth.users')
      AND i.indisunique
      AND i.indisvalid
      AND i.indislive
      AND i.indimmediate
      AND i.indpred IS NULL
      AND i.indnkeyatts = 1
      AND i.indkey[0] = v_auth_id_attnum
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: auth.users.id must have a valid, non-partial, non-deferrable unique key';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname = ANY (ARRAY[
        'profiles',
        'service_categories',
        'technician_profiles',
        'addresses',
        'technician_service_categories'
      ])
      AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: a target public relation already exists; inspect it before proceeding';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_class c
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname = ANY (ARRAY[
        'addresses_one_default_per_user_idx',
        'addresses_user_id_idx',
        'idx_technician_categories_category',
        'idx_technician_profiles_status'
      ])
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: a target public index/relation name already exists';
  END IF;

  IF pg_catalog.to_regprocedure('public.set_updated_at()') IS NOT NULL
     OR pg_catalog.to_regprocedure('public.handle_new_user()') IS NOT NULL
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_trigger t
       WHERE t.tgrelid = pg_catalog.to_regclass('auth.users')
         AND NOT t.tgisinternal
     ) THEN
    RAISE EXCEPTION
      'Preflight failed: a target trigger function or user-defined auth.users trigger already exists; inspect before proceeding';
  END IF;

  SELECT pg_catalog.string_agg(
    pg_catalog.format(
      'role %I has default table privileges [%s] (grant option: %s, effective BYPASSRLS role: %s); effective roles: [%s]',
      findings.grantee_name,
      findings.privileges,
      findings.has_grant_option,
      findings.has_bypassrls,
      findings.effective_roles
    ),
    '; '
  )
  INTO v_custom_acl_findings
  FROM (
    SELECT
      grantee.rolname AS grantee_name,
      pg_catalog.string_agg(
        DISTINCT acl.privilege_type,
        ', ' ORDER BY acl.privilege_type
      ) AS privileges,
      pg_catalog.bool_or(acl.is_grantable) AS has_grant_option,
      pg_catalog.string_agg(
        DISTINCT recipient.rolname,
        ', ' ORDER BY recipient.rolname
      ) AS effective_roles,
      pg_catalog.bool_or(recipient.rolbypassrls) AS has_bypassrls
    FROM pg_catalog.pg_default_acl d
    CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) acl
    JOIN pg_catalog.pg_roles grantee
      ON grantee.oid = acl.grantee
    JOIN pg_catalog.pg_roles recipient
      ON recipient.oid = grantee.oid
      OR pg_catalog.pg_has_role(recipient.oid, grantee.oid, 'MEMBER')
    WHERE d.defaclrole = (
        SELECT owner_role.oid
        FROM pg_catalog.pg_roles owner_role
        WHERE owner_role.rolname = current_user
      )
      AND d.defaclobjtype = 'r'
      AND d.defaclnamespace IN (0::oid, 'public'::regnamespace)
      AND acl.privilege_type = ANY (ARRAY[
        'SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'TRIGGER', 'REFERENCES'
      ]::text[])
      AND acl.grantee <> 0::oid
      AND acl.grantee <> d.defaclrole
      AND grantee.rolname NOT IN ('anon', 'authenticated', 'service_role')
      AND NOT recipient.rolsuper
      AND recipient.oid <> (
        SELECT owner_role.oid
        FROM pg_catalog.pg_roles owner_role
        WHERE owner_role.rolname = current_user
      )
    GROUP BY grantee.rolname
  ) findings;

  IF v_custom_acl_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: custom default table ACL privileges require review: %',
      v_custom_acl_findings;
  END IF;

  SELECT pg_catalog.string_agg(
    DISTINCT CASE
      WHEN d.defaclnamespace = 0::oid
        THEN 'global default ACL'
      ELSE 'public-schema default ACL'
    END,
    ', '
  )
  INTO v_public_select_findings
  FROM pg_catalog.pg_default_acl d
  CROSS JOIN LATERAL pg_catalog.aclexplode(d.defaclacl) acl
  WHERE d.defaclrole = (
      SELECT owner_role.oid
      FROM pg_catalog.pg_roles owner_role
      WHERE owner_role.rolname = current_user
    )
    AND d.defaclobjtype = 'r'
    AND d.defaclnamespace IN (0::oid, 'public'::regnamespace)
    AND acl.grantee = 0::oid
    AND acl.privilege_type = 'SELECT';

  IF v_public_select_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: PUBLIC has default SELECT on new tables via %',
      v_public_select_findings;
  END IF;

  WITH expected_internal_roles(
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
  INTO v_internal_role_findings
  FROM expected_internal_roles expected
  LEFT JOIN pg_catalog.pg_roles actual
    ON actual.rolname::text = expected.role_name
  WHERE actual.oid IS NULL
     OR actual.rolsuper IS DISTINCT FROM expected.rolsuper
     OR actual.rolbypassrls IS DISTINCT FROM expected.rolbypassrls
     OR actual.rolinherit IS DISTINCT FROM expected.rolinherit
     OR actual.rolcanlogin IS DISTINCT FROM expected.rolcanlogin;

  IF v_internal_role_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: Supabase internal role attributes differ from the expected topology: %',
      v_internal_role_findings;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_attribute
    WHERE attrelid = 'pg_catalog.pg_auth_members'::regclass
      AND attname = 'inherit_option'
      AND NOT attisdropped
  ) OR NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_attribute
    WHERE attrelid = 'pg_catalog.pg_auth_members'::regclass
      AND attname = 'set_option'
      AND NOT attisdropped
  ) THEN
    RAISE EXCEPTION
      'Preflight failed: PostgreSQL cannot expose membership INHERIT/SET options; internal role topology cannot be verified';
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
      'unexpected membership edge %I -> %I',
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
      'missing expected membership edge %I -> %I',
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
      'membership edge %I -> %I has unexpected options (ADMIN=%s, INHERIT=%s, SET=%s)',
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
    INTO v_internal_membership_findings
  FROM membership_findings;

  IF v_internal_membership_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: Supabase internal role memberships differ from the expected topology: %',
      v_internal_membership_findings;
  END IF;

  -- The roles above are exempted only after their attributes and exact memberships are verified.
  WITH planned_api_grants(api_role, table_name, privilege_name) AS (
    VALUES
      ('anon', 'service_categories', 'SELECT'),
      ('authenticated', 'profiles', 'SELECT'),
      ('authenticated', 'service_categories', 'SELECT'),
      ('authenticated', 'technician_profiles', 'SELECT'),
      ('authenticated', 'addresses', 'SELECT'),
      ('authenticated', 'technician_service_categories', 'SELECT'),
      ('authenticated', 'profiles', 'UPDATE'),
      ('authenticated', 'technician_profiles', 'UPDATE'),
      ('authenticated', 'technician_service_categories', 'INSERT'),
      ('authenticated', 'technician_service_categories', 'DELETE')
  ),
  membership_findings(role_name, privilege_scope) AS (
    SELECT
      recipient.rolname,
      pg_catalog.format(
        '%I.%I privilege %s',
        grant_item.api_role,
        grant_item.table_name,
        grant_item.privilege_name
      )
    FROM planned_api_grants grant_item
    JOIN pg_catalog.pg_roles api_role
      ON api_role.rolname::text = grant_item.api_role
    JOIN pg_catalog.pg_roles recipient
      ON recipient.oid = api_role.oid
      OR pg_catalog.pg_has_role(recipient.oid, api_role.oid, 'MEMBER')
    WHERE recipient.oid <> api_role.oid
      AND recipient.rolname NOT IN (
        'authenticator',
        'supabase_storage_admin',
        'supabase_realtime_admin'
      )
      AND recipient.oid <> (
        SELECT owner_role.oid
        FROM pg_catalog.pg_roles owner_role
        WHERE owner_role.rolname = current_user
      )
      AND NOT recipient.rolsuper

    UNION ALL

    SELECT
      recipient.rolname,
      pg_catalog.format(
        'BYPASSRLS role in effective SELECT path on public.%I via API role %I',
        grant_item.table_name,
        grant_item.api_role
      )
    FROM planned_api_grants grant_item
    JOIN pg_catalog.pg_roles api_role
      ON api_role.rolname::text = grant_item.api_role
    JOIN pg_catalog.pg_roles recipient
      ON recipient.oid = api_role.oid
      OR pg_catalog.pg_has_role(recipient.oid, api_role.oid, 'MEMBER')
    WHERE grant_item.privilege_name = 'SELECT'
      AND (api_role.rolbypassrls OR recipient.rolbypassrls)
      AND NOT recipient.rolsuper
      AND recipient.oid <> (
        SELECT owner_role.oid
        FROM pg_catalog.pg_roles owner_role
        WHERE owner_role.rolname = current_user
      )

    UNION ALL

    SELECT
      recipient.rolname,
      'table-owner privileges (SELECT, INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER, REFERENCES) on all five target tables'
    FROM pg_catalog.pg_roles recipient
    JOIN pg_catalog.pg_roles owner_role
      ON owner_role.rolname = current_user
    WHERE pg_catalog.pg_has_role(
        recipient.oid, owner_role.oid, 'MEMBER'
      )
      AND recipient.oid <> owner_role.oid
      AND NOT recipient.rolsuper
  )
  SELECT pg_catalog.string_agg(
    pg_catalog.format(
      'role %I can inherit or assume %s',
      finding.role_name,
      finding.privilege_scope
    ),
    '; '
  )
  INTO v_api_membership_findings
  FROM membership_findings finding;

  IF v_api_membership_findings IS NOT NULL THEN
    RAISE EXCEPTION
      'Preflight failed: custom role memberships may receive planned API table privileges: %',
      v_api_membership_findings;
  END IF;
END;
$preflight$;

CREATE TABLE public.profiles (
  id uuid NOT NULL,
  email text,
  full_name text NOT NULL,
  phone text,
  role text DEFAULT 'customer'::text NOT NULL,
  created_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  updated_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  CONSTRAINT profiles_role_check
    CHECK (role = ANY (ARRAY['customer'::text, 'technician'::text])),
  CONSTRAINT profiles_pkey PRIMARY KEY (id),
  CONSTRAINT profiles_id_fkey
    FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE TABLE public.service_categories (
  id uuid DEFAULT pg_catalog.gen_random_uuid() NOT NULL,
  name text NOT NULL,
  slug text NOT NULL,
  description text,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  updated_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  CONSTRAINT service_categories_pkey PRIMARY KEY (id),
  CONSTRAINT service_categories_name_key UNIQUE (name),
  CONSTRAINT service_categories_slug_key UNIQUE (slug)
);

CREATE TABLE public.technician_profiles (
  profile_id uuid NOT NULL,
  years_experience integer DEFAULT 0 NOT NULL,
  service_radius_km integer DEFAULT 15 NOT NULL,
  service_area text,
  bio text,
  status text DEFAULT 'pending'::text NOT NULL,
  approved_at timestamp with time zone,
  rejected_reason text,
  created_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  updated_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  other_service_description text,
  avatar_path text,
  CONSTRAINT technician_profiles_pkey PRIMARY KEY (profile_id),
  CONSTRAINT technician_profiles_profile_id_fkey
    FOREIGN KEY (profile_id) REFERENCES public.profiles(id) ON DELETE CASCADE,
  CONSTRAINT technician_profiles_service_radius_km_check
    CHECK (service_radius_km > 0),
  CONSTRAINT technician_profiles_status_check
    CHECK (status = ANY (
      ARRAY['pending'::text, 'approved'::text, 'rejected'::text, 'suspended'::text]
    )),
  CONSTRAINT technician_profiles_years_experience_check
    CHECK (years_experience >= 0)
);

CREATE TABLE public.addresses (
  id uuid DEFAULT pg_catalog.gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  label text NOT NULL,
  recipient_name text NOT NULL,
  phone text NOT NULL,
  address_line text NOT NULL,
  subdistrict text NOT NULL,
  district text NOT NULL,
  province text NOT NULL,
  postal_code text NOT NULL,
  additional_details text,
  is_default boolean DEFAULT false NOT NULL,
  created_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  updated_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  CONSTRAINT addresses_pkey PRIMARY KEY (id),
  CONSTRAINT addresses_user_id_fkey
    FOREIGN KEY (user_id) REFERENCES public.profiles(id) ON DELETE CASCADE,
  CONSTRAINT addresses_additional_details_check
    CHECK (additional_details IS NULL OR char_length(additional_details) <= 500),
  CONSTRAINT addresses_address_line_check
    CHECK (char_length(btrim(address_line)) BETWEEN 1 AND 300),
  CONSTRAINT addresses_district_check
    CHECK (char_length(btrim(district)) BETWEEN 1 AND 150),
  CONSTRAINT addresses_label_check
    CHECK (char_length(btrim(label)) BETWEEN 1 AND 50),
  CONSTRAINT addresses_phone_check
    CHECK (char_length(btrim(phone)) BETWEEN 1 AND 30),
  CONSTRAINT addresses_postal_code_check
    CHECK (postal_code ~ '^[0-9]{5}$'::text),
  CONSTRAINT addresses_province_check
    CHECK (char_length(btrim(province)) BETWEEN 1 AND 150),
  CONSTRAINT addresses_recipient_name_check
    CHECK (char_length(btrim(recipient_name)) BETWEEN 1 AND 150),
  CONSTRAINT addresses_subdistrict_check
    CHECK (char_length(btrim(subdistrict)) BETWEEN 1 AND 150)
);

CREATE TABLE public.technician_service_categories (
  technician_profile_id uuid NOT NULL,
  category_id uuid NOT NULL,
  created_at timestamp with time zone DEFAULT pg_catalog.now() NOT NULL,
  CONSTRAINT technician_service_categories_pkey
    PRIMARY KEY (technician_profile_id, category_id),
  CONSTRAINT technician_service_categories_category_id_fkey
    FOREIGN KEY (category_id)
    REFERENCES public.service_categories(id) ON DELETE RESTRICT,
  CONSTRAINT technician_service_categories_technician_profile_id_fkey
    FOREIGN KEY (technician_profile_id)
    REFERENCES public.technician_profiles(profile_id) ON DELETE CASCADE
);

CREATE INDEX addresses_user_id_idx
  ON public.addresses USING btree (user_id);
CREATE UNIQUE INDEX addresses_one_default_per_user_idx
  ON public.addresses USING btree (user_id) WHERE is_default;
CREATE INDEX idx_technician_categories_category
  ON public.technician_service_categories USING btree (category_id);
CREATE INDEX idx_technician_profiles_status
  ON public.technician_profiles USING btree (status);

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.technician_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.technician_service_categories ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can view own profile"
  ON public.profiles FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = id);
CREATE POLICY "Users can update own profile"
  ON public.profiles FOR UPDATE TO authenticated
  USING ((SELECT auth.uid()) = id)
  WITH CHECK ((SELECT auth.uid()) = id);

CREATE POLICY "Anyone can view active categories"
  ON public.service_categories FOR SELECT TO anon, authenticated
  USING (is_active = true);

CREATE POLICY "Technicians can view own application"
  ON public.technician_profiles FOR SELECT TO authenticated
  USING (profile_id = (SELECT auth.uid()));
CREATE POLICY "Technicians can update own application"
  ON public.technician_profiles FOR UPDATE TO authenticated
  USING (profile_id = (SELECT auth.uid()))
  WITH CHECK (profile_id = (SELECT auth.uid()));

CREATE POLICY "Users can read their own addresses"
  ON public.addresses FOR SELECT TO authenticated
  USING ((SELECT auth.uid()) = user_id);

CREATE POLICY "Technicians can view own service categories"
  ON public.technician_service_categories FOR SELECT TO authenticated
  USING (technician_profile_id = (SELECT auth.uid()));
CREATE POLICY "Technicians can insert own service categories"
  ON public.technician_service_categories FOR INSERT TO authenticated
  WITH CHECK (
    technician_profile_id = (SELECT auth.uid())
    AND EXISTS (
      SELECT 1
      FROM public.service_categories c
      WHERE c.id = category_id AND c.is_active = true
    )
  );
CREATE POLICY "Technicians can delete own service categories"
  ON public.technician_service_categories FOR DELETE TO authenticated
  USING (technician_profile_id = (SELECT auth.uid()));

-- Clear any default table ACLs for these objects, then grant only required access.
REVOKE ALL ON TABLE
  public.profiles,
  public.service_categories,
  public.technician_profiles,
  public.addresses,
  public.technician_service_categories
FROM PUBLIC, anon, authenticated, service_role;

GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;
GRANT SELECT ON TABLE public.profiles TO authenticated;
GRANT UPDATE (full_name, phone) ON TABLE public.profiles TO authenticated;
GRANT SELECT ON TABLE public.service_categories TO anon, authenticated;
GRANT SELECT ON TABLE public.technician_profiles TO authenticated;
GRANT UPDATE (
  years_experience,
  service_radius_km,
  service_area,
  bio,
  other_service_description
) ON TABLE public.technician_profiles TO authenticated;
GRANT SELECT ON TABLE public.addresses TO authenticated;
GRANT SELECT, INSERT, DELETE
  ON TABLE public.technician_service_categories TO authenticated;

CREATE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  NEW.updated_at := pg_catalog.now();
  RETURN NEW;
END;
$function$;

CREATE TRIGGER addresses_set_updated_at
  BEFORE UPDATE ON public.addresses
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER profiles_set_updated_at
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER service_categories_set_updated_at
  BEFORE UPDATE ON public.service_categories
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER technician_profiles_set_updated_at
  BEFORE UPDATE ON public.technician_profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

CREATE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  user_role text;
  years_experience_text text;
  years_experience_normalized text;
  years_experience integer := 0;
  service_radius_km_text text;
  service_radius_km_normalized text;
  service_radius_km integer := 15;
BEGIN
  user_role := CASE
    WHEN NEW.raw_user_meta_data ->> 'role' = 'technician'
      THEN 'technician'
    ELSE 'customer'
  END;

  INSERT INTO public.profiles (
    id, email, full_name, phone, role
  )
  VALUES (
    NEW.id,
    NEW.email,
    COALESCE(NULLIF(NEW.raw_user_meta_data ->> 'full_name', ''), 'New User'),
    NEW.raw_user_meta_data ->> 'phone',
    user_role
  );

  IF user_role = 'technician' THEN
    years_experience_text := NULLIF(
      pg_catalog.btrim(NEW.raw_user_meta_data ->> 'years_experience'),
      ''
    );
    IF years_experience_text ~ '^[0-9]+$' THEN
      years_experience_normalized :=
        pg_catalog.ltrim(years_experience_text, '0');
      IF years_experience_normalized = '' THEN
        years_experience_normalized := '0';
      END IF;
      IF pg_catalog.length(years_experience_normalized) < 10
         OR (
           pg_catalog.length(years_experience_normalized) = 10
           AND years_experience_normalized COLLATE "C" <= '2147483647'
         ) THEN
        years_experience := years_experience_normalized::integer;
      END IF;
    END IF;

    service_radius_km_text := NULLIF(
      pg_catalog.btrim(NEW.raw_user_meta_data ->> 'service_radius_km'),
      ''
    );
    IF service_radius_km_text ~ '^[0-9]+$' THEN
      service_radius_km_normalized :=
        pg_catalog.ltrim(service_radius_km_text, '0');
      IF service_radius_km_normalized = '' THEN
        service_radius_km_normalized := '0';
      END IF;
      IF pg_catalog.length(service_radius_km_normalized) < 10
         OR (
           pg_catalog.length(service_radius_km_normalized) = 10
           AND service_radius_km_normalized COLLATE "C" <= '2147483647'
         ) THEN
        IF service_radius_km_normalized::integer > 0 THEN
          service_radius_km := service_radius_km_normalized::integer;
        END IF;
      END IF;
    END IF;

    INSERT INTO public.technician_profiles (
      profile_id,
      years_experience,
      service_radius_km,
      service_area,
      bio,
      status
    )
    VALUES (
      NEW.id,
      years_experience,
      service_radius_km,
      NEW.raw_user_meta_data ->> 'service_area',
      NEW.raw_user_meta_data ->> 'bio',
      'pending'
    );
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER fixmatch_handle_new_user
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

-- Trigger functions are not exposed as client-callable RPCs.
REVOKE ALL ON FUNCTION public.set_updated_at()
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.handle_new_user()
  FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
