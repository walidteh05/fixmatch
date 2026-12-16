-- Add optional legacy-compatible coordinates to saved addresses and bookings.
-- New address/booking RPCs will enforce coordinates in a later phase.
BEGIN;

ALTER TABLE public.addresses
  ADD COLUMN latitude double precision,
  ADD COLUMN longitude double precision,
  ADD CONSTRAINT addresses_coordinate_pair_check CHECK (
    (latitude IS NULL) = (longitude IS NULL)
  ),
  ADD CONSTRAINT addresses_latitude_range_check CHECK (
    latitude IS NULL OR latitude BETWEEN -90 AND 90
  ),
  ADD CONSTRAINT addresses_longitude_range_check CHECK (
    longitude IS NULL OR longitude BETWEEN -180 AND 180
  );

ALTER TABLE public.bookings
  ADD COLUMN address_latitude_snapshot double precision,
  ADD COLUMN address_longitude_snapshot double precision,
  ADD CONSTRAINT bookings_address_coordinate_pair_check CHECK (
    (address_latitude_snapshot IS NULL)
      = (address_longitude_snapshot IS NULL)
  ),
  ADD CONSTRAINT bookings_address_latitude_range_check CHECK (
    address_latitude_snapshot IS NULL
    OR address_latitude_snapshot BETWEEN -90 AND 90
  ),
  ADD CONSTRAINT bookings_address_longitude_range_check CHECK (
    address_longitude_snapshot IS NULL
    OR address_longitude_snapshot BETWEEN -180 AND 180
  );

ALTER TABLE public.bookings
  DROP CONSTRAINT bookings_pii_state_check,
  ADD CONSTRAINT bookings_pii_state_check CHECK (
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
      AND address_latitude_snapshot IS NULL
      AND address_longitude_snapshot IS NULL
    )
  );

CREATE OR REPLACE FUNCTION public.booking_account_delete_redact()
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
    address_latitude_snapshot = NULL,
    address_longitude_snapshot = NULL,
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

ALTER FUNCTION public.booking_account_delete_redact() OWNER TO postgres;

COMMIT;
