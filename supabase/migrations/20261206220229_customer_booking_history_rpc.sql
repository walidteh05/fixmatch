BEGIN;

CREATE FUNCTION public.get_customer_booking_history(
  p_booking_id uuid DEFAULT NULL
)
RETURNS TABLE (
  booking_id uuid,
  technician_name text,
  service_category_id uuid,
  service_category_name text,
  scheduled_at timestamp with time zone,
  problem_description text,
  status text,
  rejection_reason_code text,
  rejection_reason_detail text,
  cancellation_reason_code text,
  cancellation_reason_detail text,
  accepted_at timestamp with time zone,
  rejected_at timestamp with time zone,
  cancelled_at timestamp with time zone,
  started_at timestamp with time zone,
  completed_at timestamp with time zone,
  status_updated_at timestamp with time zone,
  created_at timestamp with time zone
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_actor_role text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking history is unavailable for this caller';
  END IF;

  SELECT p.role
    INTO v_actor_role
  FROM public.profiles p
  WHERE p.id = v_user_id;

  IF NOT FOUND OR v_actor_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Booking history is unavailable for this caller';
  END IF;

  RETURN QUERY
  SELECT
    b.id,
    technician.full_name,
    b.service_category_id,
    category.name,
    b.scheduled_at,
    b.problem_description,
    b.status,
    b.rejection_reason_code,
    b.rejection_reason_detail,
    b.cancellation_reason_code,
    b.cancellation_reason_detail,
    b.accepted_at,
    b.rejected_at,
    b.cancelled_at,
    b.started_at,
    b.completed_at,
    b.status_updated_at,
    b.created_at
  FROM public.bookings b
  LEFT JOIN public.profiles technician
    ON technician.id = b.technician_profile_id
  JOIN public.service_categories category
    ON category.id = b.service_category_id
  WHERE b.customer_profile_id = v_user_id
    AND (p_booking_id IS NULL OR b.id = p_booking_id)
  ORDER BY b.created_at DESC, b.id DESC;
END;
$function$;

ALTER FUNCTION public.get_customer_booking_history(uuid)
  OWNER TO postgres;

REVOKE ALL ON FUNCTION public.get_customer_booking_history(uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_customer_booking_history(uuid)
  TO authenticated;

COMMIT;
