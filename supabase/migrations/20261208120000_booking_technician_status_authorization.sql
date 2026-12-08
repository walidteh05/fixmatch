-- Enforce technician account status inside the existing Booking RPCs.
-- This migration preserves the current signatures, transition state machine,
-- RPC result shapes, row-locking order, owner, and EXECUTE grants.
BEGIN;

CREATE OR REPLACE FUNCTION public.transition_booking(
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
  v_technician_status text;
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

  SELECT tp.status
    INTO v_technician_status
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

  IF p_target_status NOT IN (
    'accepted', 'rejected', 'cancelled', 'in_progress', 'completed'
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Unsupported target status';
  END IF;

  -- Customer cancellation stays independent of the assigned technician status.
  -- Technicians may operate normally only when approved. Suspended technicians
  -- can continue accepted work but cannot accept or reject pending bookings.
  IF v_actor_role = 'technician'
     AND (
       v_user_id <> v_booking.technician_profile_id
       OR v_technician_status NOT IN ('approved', 'suspended')
       OR (
         v_technician_status = 'suspended'
         AND p_target_status NOT IN ('in_progress', 'completed')
       )
     ) THEN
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

CREATE OR REPLACE FUNCTION public.get_booking_details(p_booking_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_booking public.bookings%ROWTYPE;
  v_actor_role text;
  v_technician_status text;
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
    -- Match transition_booking's technician-profile-before-booking lock order.
    -- This serializes status changes and booking transitions with detail reads.
    SELECT tp.status
      INTO v_technician_status
    FROM public.technician_profiles tp
    WHERE tp.profile_id = v_user_id
    FOR SHARE;

    IF NOT FOUND OR v_technician_status NOT IN ('approved', 'suspended') THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = 'Booking is unavailable for this caller';
    END IF;

    SELECT b.*
      INTO v_booking
    FROM public.bookings b
    WHERE b.id = p_booking_id
      AND b.technician_profile_id = v_user_id
    FOR SHARE;

    IF NOT FOUND
       OR (
         v_technician_status = 'suspended'
         AND v_booking.status NOT IN ('accepted', 'in_progress')
       ) THEN
      RAISE EXCEPTION USING
        ERRCODE = '42501',
        MESSAGE = 'Booking is unavailable for this caller';
    END IF;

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

ALTER FUNCTION public.transition_booking(uuid, text, text)
  OWNER TO postgres;
ALTER FUNCTION public.get_booking_details(uuid)
  OWNER TO postgres;

REVOKE ALL ON FUNCTION public.transition_booking(uuid, text, text)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.get_booking_details(uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.transition_booking(uuid, text, text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_booking_details(uuid)
  TO authenticated;

COMMIT;
