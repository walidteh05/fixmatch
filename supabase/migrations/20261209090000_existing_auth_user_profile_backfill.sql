BEGIN;

-- Serialize the one-time backfill with Auth user creation. SHARE ROW EXCLUSIVE
-- conflicts with the ROW EXCLUSIVE lock taken by INSERT/UPDATE/DELETE, while
-- keeping ordinary reads available. Keep this order stable to reduce deadlock
-- risk: Auth -> profiles -> technician_profiles.
LOCK TABLE auth.users IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.profiles IN SHARE ROW EXCLUSIVE MODE;
LOCK TABLE public.technician_profiles IN SHARE ROW EXCLUSIVE MODE;

-- Existing mismatches must be reviewed explicitly; never repair them by
-- changing an existing role or technician status.
DO $preflight$
DECLARE
  v_orphan_profiles bigint;
  v_orphan_technician_profiles bigint;
  v_technicians_without_application bigint;
  v_non_technicians_with_application bigint;
BEGIN
  SELECT count(*) INTO v_orphan_profiles
  FROM public.profiles AS profile
  WHERE NOT EXISTS (
    SELECT 1 FROM auth.users AS auth_user WHERE auth_user.id = profile.id
  );

  SELECT count(*) INTO v_orphan_technician_profiles
  FROM public.technician_profiles AS technician
  WHERE NOT EXISTS (
    SELECT 1 FROM public.profiles AS profile
    WHERE profile.id = technician.profile_id
  );

  SELECT count(*) INTO v_technicians_without_application
  FROM public.profiles AS profile
  WHERE profile.role = 'technician'
    AND NOT EXISTS (
      SELECT 1 FROM public.technician_profiles AS technician
      WHERE technician.profile_id = profile.id
    );

  SELECT count(*) INTO v_non_technicians_with_application
  FROM public.technician_profiles AS technician
  JOIN public.profiles AS profile ON profile.id = technician.profile_id
  WHERE profile.role IS DISTINCT FROM 'technician';

  IF v_orphan_profiles > 0
     OR v_orphan_technician_profiles > 0
     OR v_technicians_without_application > 0
     OR v_non_technicians_with_application > 0 THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Existing Auth profile backfill aborted: role/profile conflicts detected',
      DETAIL = pg_catalog.format(
        'orphan_profiles=%s, orphan_technician_profiles=%s, technician_roles_without_profiles=%s, non_technician_roles_with_technician_profiles=%s',
        v_orphan_profiles,
        v_orphan_technician_profiles,
        v_technicians_without_application,
        v_non_technicians_with_application
      );
  END IF;
END;
$preflight$;

-- Replace the signup trigger in the same transaction as the backfill. The
-- existing metadata role may request a Technician application, but its status
-- is always initialized as pending; metadata never creates Admin grants or
-- approves a Technician.
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  user_role text;
  stored_profile_role text;
  profile_inserted boolean;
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
    COALESCE(NULLIF(pg_catalog.btrim(NEW.raw_user_meta_data ->> 'full_name'), ''), 'New User'),
    NEW.raw_user_meta_data ->> 'phone',
    user_role
  )
  ON CONFLICT (id) DO NOTHING;
  profile_inserted := FOUND;

  SELECT profile.role INTO stored_profile_role
  FROM public.profiles AS profile
  WHERE profile.id = NEW.id;

  IF NOT FOUND OR stored_profile_role IS DISTINCT FROM user_role THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Auth signup aborted: existing profile conflicts with requested account type';
  END IF;

  IF NOT profile_inserted
     AND stored_profile_role = 'technician'
     AND NOT EXISTS (
       SELECT 1 FROM public.technician_profiles AS technician
       WHERE technician.profile_id = NEW.id
     ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Auth signup aborted: existing Technician profile has no technician application';
  END IF;

  IF NOT profile_inserted
     AND stored_profile_role = 'customer'
     AND EXISTS (
       SELECT 1 FROM public.technician_profiles AS technician
       WHERE technician.profile_id = NEW.id
     ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Auth signup aborted: existing customer profile conflicts with a Technician application';
  END IF;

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
    )
    ON CONFLICT (profile_id) DO NOTHING;
  END IF;

  RETURN NEW;
END;
$function$;

ALTER FUNCTION public.handle_new_user() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.handle_new_user()
  FROM PUBLIC, anon, authenticated, service_role;

-- Backfill only missing profiles. User metadata is used only for display
-- fields; every account without a profile receives the least-privilege role.
INSERT INTO public.profiles (id, email, full_name, phone, role)
SELECT
  auth_user.id,
  auth_user.email,
  COALESCE(
    NULLIF(pg_catalog.btrim(auth_user.raw_user_meta_data ->> 'full_name'), ''),
    'New User'
  ),
  auth_user.raw_user_meta_data ->> 'phone',
  'customer'
FROM auth.users AS auth_user
WHERE NOT EXISTS (
  SELECT 1 FROM public.profiles AS profile WHERE profile.id = auth_user.id
)
ON CONFLICT (id) DO NOTHING;

-- Fail atomically if the migration did not establish its required end state.
DO $postcondition$
DECLARE
  v_auth_users_without_profile bigint;
  v_orphan_profiles bigint;
  v_technicians_without_application bigint;
  v_non_technicians_with_application bigint;
BEGIN
  SELECT count(*) INTO v_auth_users_without_profile
  FROM auth.users AS auth_user
  WHERE NOT EXISTS (
    SELECT 1 FROM public.profiles AS profile WHERE profile.id = auth_user.id
  );

  SELECT count(*) INTO v_orphan_profiles
  FROM public.profiles AS profile
  WHERE NOT EXISTS (
    SELECT 1 FROM auth.users AS auth_user WHERE auth_user.id = profile.id
  );

  SELECT count(*) INTO v_technicians_without_application
  FROM public.profiles AS profile
  WHERE profile.role = 'technician'
    AND NOT EXISTS (
      SELECT 1 FROM public.technician_profiles AS technician
      WHERE technician.profile_id = profile.id
    );

  SELECT count(*) INTO v_non_technicians_with_application
  FROM public.technician_profiles AS technician
  JOIN public.profiles AS profile ON profile.id = technician.profile_id
  WHERE profile.role IS DISTINCT FROM 'technician';

  IF v_auth_users_without_profile > 0
     OR v_orphan_profiles > 0
     OR v_technicians_without_application > 0
     OR v_non_technicians_with_application > 0 THEN
    RAISE EXCEPTION USING
      ERRCODE = '23514',
      MESSAGE = 'Existing Auth profile backfill postcondition failed',
      DETAIL = pg_catalog.format(
        'auth_users_without_profile=%s, orphan_profiles=%s, technician_roles_without_profiles=%s, non_technician_roles_with_technician_profiles=%s',
        v_auth_users_without_profile,
        v_orphan_profiles,
        v_technicians_without_application,
        v_non_technicians_with_application
      );
  END IF;
END;
$postcondition$;

COMMIT;
