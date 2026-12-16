BEGIN;

CREATE OR REPLACE FUNCTION public.set_default_address(p_address_id uuid)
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

CREATE OR REPLACE FUNCTION public.delete_customer_address(p_address_id uuid)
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

  DELETE FROM public.addresses a
    WHERE a.id = p_address_id AND a.user_id = v_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Address is unavailable';
  END IF;
  -- bookings.address_id uses ON DELETE SET NULL; its immutable address snapshot
  -- columns are untouched by that FK action.
END;
$function$;

-- CREATE OR REPLACE preserves the existing function owner and ACLs. Do not
-- change either without verified Local Catalog evidence and approval.

COMMIT;
