-- Standalone Production Booking-create draft derived from
-- supabase/migrations/20261206040000_booking_schema.sql.
-- Manual review only. Do not run with `supabase db push` or against any
-- environment until target identity, privileges, and migration-history
-- handling have been approved.
--
-- Scope: public.bookings, its source-defined constraints/indexes/RLS/table
-- grants, the source-defined public.create_booking RPC and grants, plus the
-- source-defined auth.users account-delete redaction trigger.
-- Deliberately excluded: transition_booking, get_booking_details,
-- bookings_set_updated_at, Address RPC, Service Category RPC, base table,
-- existing data rows, and migration ledger entries.

BEGIN;

DO $preflight$
DECLARE
  v_findings text;
BEGIN
  IF current_user <> 'postgres' THEN
    RAISE EXCEPTION
      'Preflight failed: expected current_user postgres; found %',
      current_user;
  END IF;

  IF current_setting('transaction_read_only') <> 'off' THEN
    RAISE EXCEPTION 'Preflight failed: this script requires a writable transaction';
  END IF;

  IF pg_catalog.to_regprocedure('auth.uid()') IS NULL
     OR pg_catalog.to_regprocedure('pg_catalog.gen_random_uuid()') IS NULL THEN
    RAISE EXCEPTION 'Preflight failed: required auth.uid()/gen_random_uuid() is missing';
  END IF;

  IF NOT pg_catalog.has_function_privilege('postgres', 'auth.uid()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Preflight failed: postgres cannot execute auth.uid()';
  END IF;

  IF NOT pg_catalog.has_schema_privilege('postgres', 'public', 'CREATE')
     OR NOT pg_catalog.has_schema_privilege('authenticated', 'public', 'USAGE') THEN
    RAISE EXCEPTION 'Preflight failed: required public schema privileges are unavailable';
  END IF;

  IF pg_catalog.to_regclass('auth.users') IS NULL
     OR NOT pg_catalog.has_table_privilege('postgres', 'auth.users', 'TRIGGER') THEN
    RAISE EXCEPTION 'Preflight failed: auth.users is missing or postgres cannot create its trigger';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'auth.users'::regclass
      AND NOT t.tgisinternal
      AND (t.tgtype & 2) = 2
      AND (t.tgtype & 8) = 8
  ) THEN
    RAISE EXCEPTION 'Preflight failed: auth.users already has a BEFORE DELETE trigger; inspect interaction before adding Booking trigger';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_roles
    WHERE rolname = 'postgres' AND (rolsuper OR rolbypassrls)
  ) THEN
    RAISE EXCEPTION 'Preflight failed: postgres must bypass RLS for the SECURITY DEFINER owner';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'authenticated')
     OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'anon')
     OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'service_role') THEN
    RAISE EXCEPTION 'Preflight failed: one or more Supabase API roles are missing';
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
    RAISE EXCEPTION 'Preflight failed: required Production base columns/types differ from Migration 0400';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.profiles'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[(SELECT a.attnum FROM pg_catalog.pg_attribute a
        WHERE a.attrelid = 'public.profiles'::regclass AND a.attname = 'id'
          AND a.attnum > 0 AND NOT a.attisdropped)]::smallint[]
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.technician_profiles'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[(SELECT a.attnum FROM pg_catalog.pg_attribute a
        WHERE a.attrelid = 'public.technician_profiles'::regclass AND a.attname = 'profile_id'
          AND a.attnum > 0 AND NOT a.attisdropped)]::smallint[]
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.service_categories'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[(SELECT a.attnum FROM pg_catalog.pg_attribute a
        WHERE a.attrelid = 'public.service_categories'::regclass AND a.attname = 'id'
          AND a.attnum > 0 AND NOT a.attisdropped)]::smallint[]
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.addresses'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[(SELECT a.attnum FROM pg_catalog.pg_attribute a
        WHERE a.attrelid = 'public.addresses'::regclass AND a.attname = 'id'
          AND a.attnum > 0 AND NOT a.attisdropped)]::smallint[]
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.technician_service_categories'::regclass
      AND c.contype = 'p'
      AND c.conkey = ARRAY[
        (SELECT a.attnum FROM pg_catalog.pg_attribute a
         WHERE a.attrelid = 'public.technician_service_categories'::regclass
           AND a.attname = 'technician_profile_id' AND a.attnum > 0 AND NOT a.attisdropped),
        (SELECT a.attnum FROM pg_catalog.pg_attribute a
         WHERE a.attrelid = 'public.technician_service_categories'::regclass
           AND a.attname = 'category_id' AND a.attnum > 0 AND NOT a.attisdropped)
      ]::smallint[]
  ) THEN
    RAISE EXCEPTION 'Preflight failed: one or more referenced base primary keys differ from Migration 0400';
  END IF;

  IF NOT pg_catalog.has_table_privilege('postgres', 'public.profiles', 'SELECT')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.profiles', 'UPDATE')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.profiles', 'REFERENCES')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.technician_profiles', 'SELECT')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.technician_profiles', 'UPDATE')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.technician_profiles', 'REFERENCES')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.service_categories', 'SELECT')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.service_categories', 'UPDATE')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.service_categories', 'REFERENCES')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.technician_service_categories', 'SELECT')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.technician_service_categories', 'UPDATE')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.addresses', 'SELECT')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.addresses', 'UPDATE')
     OR NOT pg_catalog.has_table_privilege('postgres', 'public.addresses', 'REFERENCES') THEN
    RAISE EXCEPTION 'Preflight failed: postgres lacks privileges required by create_booking reads, row locks, or new foreign keys';
  END IF;

  IF pg_catalog.to_regclass('public.bookings') IS NOT NULL
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public'
         AND p.proname IN ('create_booking', 'booking_account_delete_redact')
     )
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_trigger t
       WHERE t.tgname = 'booking_account_delete_redact'
         AND NOT t.tgisinternal
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_proc p
       JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public'
         AND p.proname = 'redact_customer_bookings_before_profile_delete'
     )
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_trigger t
       WHERE t.tgrelid = 'public.profiles'::regclass
         AND t.tgname = 'profiles_redact_customer_bookings_before_delete'
         AND NOT t.tgisinternal
     )
     OR EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
       JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public'
         AND c.relname IN (
           'bookings_customer_created_at_idx',
           'bookings_technician_status_scheduled_at_idx',
           'bookings_service_category_id_idx',
           'bookings_address_id_idx'
         )
     ) THEN
    RAISE EXCEPTION 'Preflight failed: a Booking table, target function/trigger, legacy profile redaction object, or target index already exists';
  END IF;

  -- Prevent default PUBLIC/custom-role ACLs from surviving the explicit
  -- least-privilege REVOKEs below. UNNEST safely handles NULL/empty ACL arrays.
  IF EXISTS (
    SELECT 1
    FROM pg_catalog.pg_default_acl d
    CROSS JOIN LATERAL pg_catalog.unnest(d.defaclacl) AS item(acl)
    WHERE d.defaclrole = 'postgres'::regrole
      AND d.defaclnamespace IN (0::oid, 'public'::regnamespace)
      AND d.defaclobjtype IN ('r', 'f')
      AND (
        pg_catalog.split_part(item.acl::text, '=', 1) = ''
        OR pg_catalog.split_part(item.acl::text, '=', 1) NOT IN
          ('postgres', 'anon', 'authenticated', 'service_role')
      )
  ) THEN
    RAISE EXCEPTION 'Preflight failed: PUBLIC or custom-role default ACL exists for postgres-created public tables/functions';
  END IF;

  -- Fail closed if an unexpected custom role can inherit/assume API or owner
  -- privileges. Do not modify role memberships here.
  SELECT pg_catalog.string_agg(r.rolname, ', ' ORDER BY r.rolname)
    INTO v_findings
  FROM pg_catalog.pg_roles r
  WHERE NOT r.rolsuper
    AND r.rolname NOT IN (
      'postgres', 'anon', 'authenticated', 'service_role', 'authenticator',
      'supabase_storage_admin', 'supabase_realtime_admin'
    )
    AND (
      EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles api_role
        WHERE api_role.rolname IN ('anon', 'authenticated', 'service_role')
          AND pg_catalog.pg_has_role(r.oid, api_role.oid, 'MEMBER')
      )
      OR pg_catalog.pg_has_role(
        r.oid,
        (SELECT owner_role.oid FROM pg_catalog.pg_roles owner_role
         WHERE owner_role.rolname = 'postgres'),
        'MEMBER'
      )
    );

  IF v_findings IS NOT NULL THEN
    RAISE EXCEPTION 'Preflight failed: custom roles inherit/assume API or owner roles: %', v_findings;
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

-- Use the account-delete behavior from Migration 0400 verbatim. It locks the
-- profile/technician/Booking rows, blocks in-progress work, closes pending or
-- accepted Bookings, and redacts both participant identities before auth.users
-- deletion cascades to profile rows.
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

ALTER FUNCTION public.booking_account_delete_redact()
  OWNER TO postgres;

REVOKE ALL ON FUNCTION public.booking_account_delete_redact()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER booking_account_delete_redact
  BEFORE DELETE ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.booking_account_delete_redact();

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

ALTER FUNCTION public.create_booking(
  uuid, uuid, uuid, timestamp with time zone, text
) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.create_booking(
  uuid, uuid, uuid, timestamp with time zone, text
) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_booking(
  uuid, uuid, uuid, timestamp with time zone, text
) TO authenticated;

DO $postflight$
DECLARE
  v_function oid;
  v_constraint_count integer;
  v_index_count integer;
BEGIN
  IF pg_catalog.to_regclass('public.bookings') IS NULL THEN
    RAISE EXCEPTION 'Postflight failed: public.bookings is missing';
  END IF;

  SELECT count(*) INTO v_constraint_count
  FROM pg_catalog.pg_constraint c
  WHERE c.conrelid = 'public.bookings'::regclass
    AND c.convalidated;
  IF v_constraint_count <> 15 THEN
    RAISE EXCEPTION 'Postflight failed: expected 15 validated Booking constraints; found %', v_constraint_count;
  END IF;

  IF EXISTS (
    SELECT expected.conname
    FROM (VALUES
      ('bookings_pkey'),
      ('bookings_customer_profile_id_fkey'),
      ('bookings_technician_profile_id_fkey'),
      ('bookings_service_category_id_fkey'),
      ('bookings_address_id_fkey'),
      ('bookings_status_check'),
      ('bookings_timestamp_state_check'),
      ('bookings_rejected_at_check'),
      ('bookings_cancelled_at_check'),
      ('bookings_started_at_check'),
      ('bookings_completed_at_check'),
      ('bookings_timestamp_order_check'),
      ('bookings_rejection_reason_check'),
      ('bookings_cancellation_reason_check'),
      ('bookings_pii_state_check')
    ) AS expected(conname)
    WHERE NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_constraint c
      WHERE c.conrelid = 'public.bookings'::regclass
        AND c.conname = expected.conname
        AND c.convalidated
    )
  ) THEN
    RAISE EXCEPTION 'Postflight failed: one or more named Migration 0400 Booking constraints are missing/unvalidated';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.bookings'::regclass
      AND c.conname = 'bookings_customer_profile_id_fkey'
      AND c.confrelid = 'public.profiles'::regclass
      AND c.confdeltype = 'n' AND c.convalidated
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.bookings'::regclass
      AND c.conname = 'bookings_technician_profile_id_fkey'
      AND c.confrelid = 'public.technician_profiles'::regclass
      AND c.confdeltype = 'r' AND c.convalidated
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.bookings'::regclass
      AND c.conname = 'bookings_service_category_id_fkey'
      AND c.confrelid = 'public.service_categories'::regclass
      AND c.confdeltype = 'r' AND c.convalidated
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint c
    WHERE c.conrelid = 'public.bookings'::regclass
      AND c.conname = 'bookings_address_id_fkey'
      AND c.confrelid = 'public.addresses'::regclass
      AND c.confdeltype = 'n' AND c.convalidated
  ) THEN
    RAISE EXCEPTION 'Postflight failed: Booking FK targets/actions differ from Migration 0400';
  END IF;

  SELECT count(*) INTO v_index_count
  FROM pg_catalog.pg_index i
  JOIN pg_catalog.pg_class idx ON idx.oid = i.indexrelid
  JOIN pg_catalog.pg_namespace n ON n.oid = idx.relnamespace
  WHERE n.nspname = 'public'
    AND i.indrelid = 'public.bookings'::regclass
    AND idx.relname IN (
      'bookings_customer_created_at_idx',
      'bookings_technician_status_scheduled_at_idx',
      'bookings_service_category_id_idx',
      'bookings_address_id_idx'
    )
    AND i.indisvalid AND i.indisready;
  IF v_index_count <> 4 THEN
    RAISE EXCEPTION 'Postflight failed: expected four valid/ready Booking indexes; found %', v_index_count;
  END IF;

  IF NOT (SELECT c.relrowsecurity AND NOT c.relforcerowsecurity
          FROM pg_catalog.pg_class c
          WHERE c.oid = 'public.bookings'::regclass) THEN
    RAISE EXCEPTION 'Postflight failed: Booking RLS state differs from source';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_policies p
    WHERE p.schemaname = 'public'
      AND p.tablename = 'bookings'
      AND p.policyname = 'bookings_select_participants'
      AND p.cmd = 'SELECT'
      AND 'authenticated' = ANY(p.roles)
      AND p.qual LIKE '%customer_profile_id%'
      AND p.qual LIKE '%technician_profile_id%'
      AND p.qual LIKE '%auth.uid%'
  ) THEN
    RAISE EXCEPTION 'Postflight failed: participant SELECT policy is missing or unexpected';
  END IF;

  IF EXISTS (
       SELECT 1
       FROM pg_catalog.pg_attribute a
       WHERE a.attrelid = 'public.bookings'::regclass
         AND a.attnum > 0 AND NOT a.attisdropped
         AND a.attname IN (
           'id', 'customer_profile_id', 'technician_profile_id',
           'service_category_id', 'scheduled_at', 'status',
           'accepted_at', 'rejected_at', 'cancelled_at', 'started_at',
           'completed_at', 'status_updated_at', 'created_at', 'updated_at'
         )
         AND NOT pg_catalog.has_column_privilege(
           'authenticated', 'public.bookings', a.attname, 'SELECT'
         )
     )
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_attribute a
       WHERE a.attrelid = 'public.bookings'::regclass
         AND a.attnum > 0 AND NOT a.attisdropped
         AND a.attname NOT IN (
           'id', 'customer_profile_id', 'technician_profile_id',
           'service_category_id', 'scheduled_at', 'status',
           'accepted_at', 'rejected_at', 'cancelled_at', 'started_at',
           'completed_at', 'status_updated_at', 'created_at', 'updated_at'
         )
         AND pg_catalog.has_column_privilege(
           'authenticated', 'public.bookings', a.attname, 'SELECT'
         )
     )
     OR pg_catalog.has_table_privilege('authenticated', 'public.bookings', 'INSERT')
     OR pg_catalog.has_table_privilege('authenticated', 'public.bookings', 'UPDATE')
     OR pg_catalog.has_table_privilege('authenticated', 'public.bookings', 'DELETE')
     OR pg_catalog.has_table_privilege('authenticated', 'public.bookings', 'TRUNCATE')
     OR pg_catalog.has_table_privilege('authenticated', 'public.bookings', 'REFERENCES')
     OR pg_catalog.has_table_privilege('anon', 'public.bookings', 'SELECT')
     OR pg_catalog.has_table_privilege('anon', 'public.bookings', 'INSERT')
     OR pg_catalog.has_table_privilege('anon', 'public.bookings', 'UPDATE')
     OR pg_catalog.has_table_privilege('anon', 'public.bookings', 'DELETE')
     OR pg_catalog.has_table_privilege('anon', 'public.bookings', 'TRUNCATE')
     OR pg_catalog.has_table_privilege('anon', 'public.bookings', 'REFERENCES')
     OR pg_catalog.has_table_privilege('service_role', 'public.bookings', 'SELECT')
     OR pg_catalog.has_table_privilege('service_role', 'public.bookings', 'INSERT')
     OR pg_catalog.has_table_privilege('service_role', 'public.bookings', 'UPDATE')
     OR pg_catalog.has_table_privilege('service_role', 'public.bookings', 'DELETE')
     OR pg_catalog.has_table_privilege('service_role', 'public.bookings', 'TRUNCATE')
     OR pg_catalog.has_table_privilege('service_role', 'public.bookings', 'REFERENCES')
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_attribute a
       WHERE a.attrelid = 'public.bookings'::regclass
         AND a.attnum > 0 AND NOT a.attisdropped
         AND (
           pg_catalog.has_column_privilege('anon', 'public.bookings', a.attname, 'SELECT')
           OR pg_catalog.has_column_privilege('anon', 'public.bookings', a.attname, 'INSERT')
           OR pg_catalog.has_column_privilege('anon', 'public.bookings', a.attname, 'UPDATE')
           OR pg_catalog.has_column_privilege('anon', 'public.bookings', a.attname, 'REFERENCES')
           OR pg_catalog.has_column_privilege('service_role', 'public.bookings', a.attname, 'SELECT')
           OR pg_catalog.has_column_privilege('service_role', 'public.bookings', a.attname, 'INSERT')
           OR pg_catalog.has_column_privilege('service_role', 'public.bookings', a.attname, 'UPDATE')
           OR pg_catalog.has_column_privilege('service_role', 'public.bookings', a.attname, 'REFERENCES')
           OR pg_catalog.has_column_privilege('authenticated', 'public.bookings', a.attname, 'INSERT')
           OR pg_catalog.has_column_privilege('authenticated', 'public.bookings', a.attname, 'UPDATE')
           OR pg_catalog.has_column_privilege('authenticated', 'public.bookings', a.attname, 'REFERENCES')
         )
     ) THEN
    RAISE EXCEPTION 'Postflight failed: Booking table grants are not least-privilege';
  END IF;

  SELECT p.oid INTO v_function
  FROM pg_catalog.pg_proc p
  WHERE p.oid = pg_catalog.to_regprocedure(
    'public.create_booking(uuid,uuid,uuid,timestamptz,text)'
  );
  IF v_function IS NULL THEN
    RAISE EXCEPTION 'Postflight failed: create_booking signature is missing';
  END IF;

  IF pg_catalog.pg_get_userbyid((SELECT p.proowner FROM pg_catalog.pg_proc p WHERE p.oid = v_function))
       IS DISTINCT FROM 'postgres'
     OR NOT (SELECT p.prosecdef FROM pg_catalog.pg_proc p WHERE p.oid = v_function)
     OR NOT ((SELECT p.proconfig FROM pg_catalog.pg_proc p WHERE p.oid = v_function)
       @> ARRAY['search_path=""']::text[])
     OR (SELECT p.prorettype FROM pg_catalog.pg_proc p WHERE p.oid = v_function)
       IS DISTINCT FROM 'uuid'::regtype::oid
     OR (SELECT p.provolatile FROM pg_catalog.pg_proc p WHERE p.oid = v_function)
       IS DISTINCT FROM 'v'
     OR pg_catalog.md5(pg_catalog.regexp_replace(
          (SELECT p.prosrc FROM pg_catalog.pg_proc p WHERE p.oid = v_function),
          '[[:space:]]+', '', 'g'
        )) IS DISTINCT FROM '355a31066ff550d2aeeca3abe7d04186' THEN
    RAISE EXCEPTION 'Postflight failed: create_booking owner/security/signature/body differs from source';
  END IF;

  IF NOT pg_catalog.has_function_privilege('authenticated', v_function, 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon', v_function, 'EXECUTE')
     OR pg_catalog.has_function_privilege('service_role', v_function, 'EXECUTE') THEN
    RAISE EXCEPTION 'Postflight failed: create_booking effective EXECUTE grants differ from source';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'auth.users'::regclass
      AND t.tgname = 'booking_account_delete_redact'
      AND NOT t.tgisinternal
      AND t.tgfoid = pg_catalog.to_regprocedure('public.booking_account_delete_redact()')
      AND t.tgtype = 11
      AND t.tgenabled IN ('O', 'A')
  ) THEN
    RAISE EXCEPTION 'Postflight failed: auth.users trigger binding/timing/row mode/enabled state is incorrect';
  END IF;

  IF (
    SELECT count(*)
    FROM pg_catalog.pg_trigger t
    WHERE t.tgname = 'booking_account_delete_redact'
      AND NOT t.tgisinternal
  ) <> 1 THEN
    RAISE EXCEPTION 'Postflight failed: duplicate Booking account-delete trigger name exists';
  END IF;

  IF (
    SELECT count(*)
    FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'auth.users'::regclass
      AND NOT t.tgisinternal
      AND (t.tgtype & 2) = 2
      AND (t.tgtype & 8) = 8
  ) <> 1 THEN
    RAISE EXCEPTION 'Postflight failed: auth.users has an unexpected BEFORE DELETE trigger inventory';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_proc p
    JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'booking_account_delete_redact'
      AND p.pronargs = 0
      AND p.prorettype = 'trigger'::regtype
      AND p.prosecdef
      AND pg_catalog.pg_get_userbyid(p.proowner) = 'postgres'
      AND p.proconfig @> ARRAY['search_path=""']::text[]
      AND pg_catalog.md5(pg_catalog.regexp_replace(
        p.prosrc, '[[:space:]]+', '', 'g'
      )) = '574cb3441157afd2d625bba4eedcd7c4'
  ) THEN
    RAISE EXCEPTION 'Postflight failed: redaction trigger function body/owner/security/search_path differs from Migration 0400';
  END IF;

  IF pg_catalog.has_function_privilege(
       'anon', 'public.booking_account_delete_redact()', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'authenticated', 'public.booking_account_delete_redact()', 'EXECUTE'
     )
     OR pg_catalog.has_function_privilege(
       'service_role', 'public.booking_account_delete_redact()', 'EXECUTE'
     )
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.pg_proc p
       CROSS JOIN LATERAL pg_catalog.unnest(
         COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))
       ) AS acl(item)
       WHERE p.oid = pg_catalog.to_regprocedure('public.booking_account_delete_redact()')
         AND pg_catalog.split_part(acl.item::text, '=', 1) = ''
         AND pg_catalog.strpos(
           pg_catalog.split_part(
             pg_catalog.split_part(acl.item::text, '=', 2), '/', 1
           ),
           'X'
         ) > 0
     ) THEN
    RAISE EXCEPTION 'Postflight failed: redaction function is executable by an API role or PUBLIC';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'redact_customer_bookings_before_profile_delete'
  ) OR EXISTS (
    SELECT 1 FROM pg_catalog.pg_trigger t
    WHERE t.tgrelid = 'public.profiles'::regclass
      AND t.tgname = 'profiles_redact_customer_bookings_before_delete'
      AND NOT t.tgisinternal
  ) THEN
    RAISE EXCEPTION 'Postflight failed: legacy profiles redaction object remains';
  END IF;
END;
$postflight$;

COMMIT;
