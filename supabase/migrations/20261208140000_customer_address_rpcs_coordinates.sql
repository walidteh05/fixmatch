-- Require coordinates for new customer addresses and booking snapshots.
-- Legacy addresses and bookings may retain NULL coordinate pairs.
BEGIN;

CREATE OR REPLACE FUNCTION public.create_customer_address(
  p_label text,
  p_recipient_name text,
  p_phone text,
  p_address_line text,
  p_subdistrict text,
  p_district text,
  p_province text,
  p_postal_code text,
  p_additional_details text,
  p_latitude double precision,
  p_longitude double precision
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_profile_role text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  SELECT p.role INTO v_profile_role
  FROM public.profiles p
  WHERE p.id = v_user_id
  FOR UPDATE;
  IF NOT FOUND OR v_profile_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Customer profile is unavailable';
  END IF;

  IF p_label IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_label)) NOT BETWEEN 1 AND 50
     OR p_recipient_name IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_recipient_name)) NOT BETWEEN 1 AND 150
     OR p_phone IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_phone)) NOT BETWEEN 1 AND 30
     OR p_address_line IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_address_line)) NOT BETWEEN 1 AND 300
     OR p_subdistrict IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_subdistrict)) NOT BETWEEN 1 AND 150
     OR p_district IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_district)) NOT BETWEEN 1 AND 150
     OR p_province IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_province)) NOT BETWEEN 1 AND 150
     OR p_postal_code IS NULL OR p_postal_code !~ '^[0-9]{5}$'
     OR (p_additional_details IS NOT NULL AND pg_catalog.char_length(p_additional_details) > 500) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid customer address input';
  END IF;

  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90
     OR p_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Valid latitude and longitude are required';
  END IF;

  INSERT INTO public.addresses (
    user_id, label, recipient_name, phone, address_line, subdistrict,
    district, province, postal_code, additional_details, latitude, longitude
  ) VALUES (
    v_user_id, p_label, p_recipient_name, p_phone, p_address_line,
    p_subdistrict, p_district, p_province, p_postal_code,
    p_additional_details, p_latitude, p_longitude
  );
END;
$function$;

-- Keep the old PostgREST signature callable by authenticated clients so it
-- returns an actionable contract error instead of a missing-function error.
CREATE OR REPLACE FUNCTION public.create_customer_address(
  p_label text,
  p_recipient_name text,
  p_phone text,
  p_address_line text,
  p_subdistrict text,
  p_district text,
  p_province text,
  p_postal_code text,
  p_additional_details text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_profile_role text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  SELECT p.role INTO v_profile_role
  FROM public.profiles p
  WHERE p.id = v_user_id
  FOR UPDATE;
  IF NOT FOUND OR v_profile_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Customer profile is unavailable';
  END IF;

  RAISE EXCEPTION USING
    ERRCODE = '22023',
    MESSAGE = 'This RPC signature is retired; update the client to pass latitude and longitude';
END;
$function$;

CREATE FUNCTION public.update_customer_address(
  p_address_id uuid,
  p_label text,
  p_recipient_name text,
  p_phone text,
  p_address_line text,
  p_subdistrict text,
  p_district text,
  p_province text,
  p_postal_code text,
  p_additional_details text,
  p_latitude double precision,
  p_longitude double precision
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_profile_role text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;

  SELECT p.role INTO v_profile_role
  FROM public.profiles p
  WHERE p.id = v_user_id
  FOR UPDATE;
  IF NOT FOUND OR v_profile_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Customer profile is unavailable';
  END IF;

  IF p_address_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Address ID is required';
  END IF;

  IF p_label IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_label)) NOT BETWEEN 1 AND 50
     OR p_recipient_name IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_recipient_name)) NOT BETWEEN 1 AND 150
     OR p_phone IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_phone)) NOT BETWEEN 1 AND 30
     OR p_address_line IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_address_line)) NOT BETWEEN 1 AND 300
     OR p_subdistrict IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_subdistrict)) NOT BETWEEN 1 AND 150
     OR p_district IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_district)) NOT BETWEEN 1 AND 150
     OR p_province IS NULL OR pg_catalog.char_length(pg_catalog.btrim(p_province)) NOT BETWEEN 1 AND 150
     OR p_postal_code IS NULL OR p_postal_code !~ '^[0-9]{5}$'
     OR (p_additional_details IS NOT NULL AND pg_catalog.char_length(p_additional_details) > 500) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Invalid customer address input';
  END IF;

  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90
     OR p_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Valid latitude and longitude are required';
  END IF;

  PERFORM 1
  FROM public.addresses a
  WHERE a.id = p_address_id AND a.user_id = v_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Address is unavailable';
  END IF;

  UPDATE public.addresses a
  SET label = p_label,
      recipient_name = p_recipient_name,
      phone = p_phone,
      address_line = p_address_line,
      subdistrict = p_subdistrict,
      district = p_district,
      province = p_province,
      postal_code = p_postal_code,
      additional_details = p_additional_details,
      latitude = p_latitude,
      longitude = p_longitude
  WHERE a.id = p_address_id AND a.user_id = v_user_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_booking(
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
  v_address_latitude double precision;
  v_address_longitude double precision;
  v_booking_id uuid;
BEGIN
  IF v_customer_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication is required';
  END IF;

  IF p_technician_profile_id IS NULL
     OR p_service_category_id IS NULL
     OR p_address_id IS NULL
     OR p_scheduled_at IS NULL
     OR p_problem_description IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Required booking input is missing';
  END IF;

  IF pg_catalog.char_length(pg_catalog.btrim(p_problem_description)) NOT BETWEEN 1 AND 4000 THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Problem description must be 1 to 4000 characters';
  END IF;

  PERFORM p.id
  FROM public.profiles p
  WHERE p.id IN (v_customer_id, p_technician_profile_id)
  ORDER BY p.id
  FOR SHARE;
  GET DIAGNOSTICS v_locked_count = ROW_COUNT;

  IF v_locked_count <> 2
     AND NOT (p_technician_profile_id = v_customer_id AND v_locked_count = 1) THEN
    RAISE EXCEPTION USING ERRCODE = '23503', MESSAGE = 'Customer or technician profile is unavailable';
  END IF;

  SELECT p.role INTO v_customer_role
  FROM public.profiles p WHERE p.id = v_customer_id;
  SELECT p.role INTO v_technician_role
  FROM public.profiles p WHERE p.id = p_technician_profile_id;

  IF v_customer_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Only customer profiles may create bookings';
  END IF;
  IF p_technician_profile_id = v_customer_id THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Self-booking is not allowed';
  END IF;
  IF v_technician_role IS DISTINCT FROM 'technician' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Selected profile is not a technician';
  END IF;

  SELECT tp.status INTO v_technician_status
  FROM public.technician_profiles tp
  WHERE tp.profile_id = p_technician_profile_id
  FOR SHARE;
  IF NOT FOUND OR v_technician_status IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Selected technician is not approved';
  END IF;

  SELECT c.is_active INTO v_category_active
  FROM public.service_categories c
  WHERE c.id = p_service_category_id
  FOR SHARE;
  IF NOT FOUND OR v_category_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Selected service category is unavailable';
  END IF;

  PERFORM link.category_id
  FROM public.technician_service_categories link
  WHERE link.technician_profile_id = p_technician_profile_id
    AND link.category_id = p_service_category_id
  FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Technician does not offer the selected service category';
  END IF;

  SELECT a.user_id, a.latitude, a.longitude
  INTO v_address_user_id, v_address_latitude, v_address_longitude
  FROM public.addresses a
  WHERE a.id = p_address_id
  FOR SHARE;
  IF NOT FOUND OR v_address_user_id IS DISTINCT FROM v_customer_id THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Selected address is unavailable';
  END IF;
  IF v_address_latitude IS NULL OR v_address_longitude IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Selected address has no saved coordinates';
  END IF;

  IF p_scheduled_at <= pg_catalog.clock_timestamp() THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Scheduled time must be in the future';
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
    address_latitude_snapshot,
    address_longitude_snapshot,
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
    a.latitude,
    a.longitude,
    p_scheduled_at,
    pg_catalog.btrim(p_problem_description)
  FROM public.addresses a
  WHERE a.id = p_address_id
    AND a.user_id = v_customer_id
    AND a.latitude IS NOT NULL
    AND a.longitude IS NOT NULL
    AND p_scheduled_at > pg_catalog.clock_timestamp()
  RETURNING id INTO v_booking_id;

  IF v_booking_id IS NULL THEN
    IF p_scheduled_at <= pg_catalog.clock_timestamp() THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Scheduled time must be in the future';
    END IF;
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Selected address is unavailable';
  END IF;

  RETURN v_booking_id;
END;
$function$;

ALTER FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision) OWNER TO postgres;
ALTER FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text) OWNER TO postgres;
ALTER FUNCTION public.update_customer_address(uuid,text,text,text,text,text,text,text,text,text,double precision,double precision) OWNER TO postgres;
ALTER FUNCTION public.set_default_address(uuid) OWNER TO postgres;
ALTER FUNCTION public.delete_customer_address(uuid) OWNER TO postgres;
ALTER FUNCTION public.create_booking(uuid,uuid,uuid,timestamp with time zone,text) OWNER TO postgres;

REVOKE ALL ON FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.update_customer_address(uuid,text,text,text,text,text,text,text,text,text,double precision,double precision)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.set_default_address(uuid)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.delete_customer_address(uuid)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.create_booking(uuid,uuid,uuid,timestamp with time zone,text)
  FROM PUBLIC, anon, service_role;

GRANT EXECUTE ON FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text,double precision,double precision)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_customer_address(uuid,text,text,text,text,text,text,text,text,text,double precision,double precision)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_default_address(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_customer_address(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.create_booking(uuid,uuid,uuid,timestamp with time zone,text)
  TO authenticated;

COMMIT;
