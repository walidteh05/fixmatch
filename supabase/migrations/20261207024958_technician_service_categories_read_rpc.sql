BEGIN;

CREATE FUNCTION public.get_technician_service_categories(
  p_technician_profile_id uuid
)
RETURNS TABLE (
  id uuid,
  name text,
  slug text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_role text;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Authentication required';
  END IF;

  SELECT p.role
    INTO v_role
  FROM public.profiles AS p
  WHERE p.id = v_user_id;

  IF NOT FOUND OR v_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION USING
      ERRCODE = '42501',
      MESSAGE = 'Customer profile is unavailable';
  END IF;

  IF p_technician_profile_id IS NULL THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'Technician profile ID is required';
  END IF;

  RETURN QUERY
  SELECT sc.id, sc.name, sc.slug
  FROM public.technician_profiles AS tp
  JOIN public.profiles AS technician
    ON technician.id = tp.profile_id
   AND technician.role = 'technician'
  JOIN public.technician_service_categories AS link
    ON link.technician_profile_id = tp.profile_id
  JOIN public.service_categories AS sc
    ON sc.id = link.category_id
  WHERE tp.profile_id = p_technician_profile_id
    AND tp.status = 'approved'
    AND sc.is_active IS TRUE
  ORDER BY sc.name, sc.id;
END;
$function$;

ALTER FUNCTION public.get_technician_service_categories(uuid)
  OWNER TO postgres;

REVOKE ALL ON FUNCTION
  public.get_technician_service_categories(uuid)
  FROM PUBLIC, anon, service_role;

GRANT EXECUTE ON FUNCTION
  public.get_technician_service_categories(uuid)
  TO authenticated;

COMMIT;
