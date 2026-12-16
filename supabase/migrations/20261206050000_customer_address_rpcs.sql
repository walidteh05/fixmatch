BEGIN;

-- Keep address writes behind ownership-checking RPCs. Reads remain governed by
-- the existing authenticated SELECT grant and RLS policy.
REVOKE INSERT, UPDATE, DELETE ON TABLE public.addresses
  FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.create_customer_address(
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

  -- Serialize with account deletion and permit address creation only for a
  -- profile that still exists and is a customer.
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

  INSERT INTO public.addresses (
    user_id, label, recipient_name, phone, address_line, subdistrict,
    district, province, postal_code, additional_details
  ) VALUES (
    v_user_id, p_label, p_recipient_name, p_phone, p_address_line,
    p_subdistrict, p_district, p_province, p_postal_code,
    p_additional_details
  );
END;
$function$;

CREATE FUNCTION public.set_default_address(p_address_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;
  IF p_address_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Address ID is required';
  END IF;

  -- Serializes all default-address changes and address deletion for this user.
  PERFORM 1 FROM public.profiles p WHERE p.id = v_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Address is unavailable';
  END IF;
  PERFORM 1 FROM public.addresses a
    WHERE a.id = p_address_id AND a.user_id = v_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Address is unavailable';
  END IF;

  UPDATE public.addresses a SET is_default = false
    WHERE a.user_id = v_user_id AND a.is_default;
  UPDATE public.addresses a SET is_default = true
    WHERE a.id = p_address_id AND a.user_id = v_user_id;
END;
$function$;

CREATE FUNCTION public.delete_customer_address(p_address_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Authentication required';
  END IF;
  IF p_address_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Address ID is required';
  END IF;

  -- Use the same per-profile lock as set_default_address to serialize changes.
  PERFORM 1 FROM public.profiles p WHERE p.id = v_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Address is unavailable';
  END IF;
  DELETE FROM public.addresses a
    WHERE a.id = p_address_id AND a.user_id = v_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Address is unavailable';
  END IF;
  -- bookings.address_id uses ON DELETE SET NULL; its immutable address snapshot
  -- columns are untouched by that FK action.
END;
$function$;

REVOKE ALL ON FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.set_default_address(uuid)
  FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.delete_customer_address(uuid)
  FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.create_customer_address(text,text,text,text,text,text,text,text,text)
  TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_default_address(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delete_customer_address(uuid) TO authenticated;

COMMIT;
