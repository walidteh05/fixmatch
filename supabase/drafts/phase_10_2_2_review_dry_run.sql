-- Read-only. Run as postgres. Resolve every FAIL before migration.
-- First create review-images manually in Storage Dashboard (private, 5242880 bytes,
-- image/jpeg, image/png, image/webp only). Do not add bucket policies in the UI.
-- Compare ALL existing storage predicates with the owner-approved bucket scopes.
-- An unexpected broad policy requires review even when name checks pass.
WITH required(rel,col,typ) AS (VALUES
  ('public.bookings','id','uuid'),('public.bookings','customer_profile_id','uuid'),
  ('public.bookings','technician_profile_id','uuid'),('public.bookings','status','text'),
  ('public.bookings','pii_redacted_at','timestamp with time zone'),
  ('public.profiles','id','uuid'),('public.profiles','full_name','text'),('public.profiles','role','text'),
  ('public.technician_profiles','profile_id','uuid'),('public.technician_profiles','status','text'),
  ('storage.objects','bucket_id','text'),('storage.objects','name','text'),('storage.objects','metadata','jsonb'),
  ('storage.buckets','id','text'),('storage.buckets','name','text'),('storage.buckets','public','boolean'),
  ('storage.buckets','file_size_limit','bigint'),('storage.buckets','allowed_mime_types','text[]')
), checks(label,ok) AS (
  SELECT rel||'.'||col||' '||typ, EXISTS (
    SELECT 1 FROM pg_attribute a WHERE a.attrelid=to_regclass(rel) AND a.attname=col
      AND NOT a.attisdropped AND a.atttypid=to_regtype(typ)) FROM required
  UNION ALL SELECT 'trusted owner and helpers',current_user='postgres'
    AND to_regprocedure('auth.uid()') IS NOT NULL AND to_regprocedure('pg_catalog.gen_random_uuid()') IS NOT NULL
    AND has_schema_privilege('authenticated',to_regnamespace('private'),'USAGE')
    AND NOT has_schema_privilege('authenticated',to_regnamespace('private'),'CREATE')
  UNION ALL SELECT 'marketplace v2 compatible',EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    WHERE p.oid=to_regprocedure('public.get_customer_approved_technicians_v2()')
      AND p.prosecdef AND p.proretset AND p.provolatile IN ('s','i')
      AND p.proowner=(SELECT oid FROM pg_roles WHERE rolname='postgres')
      AND has_function_privilege('authenticated',p.oid,'EXECUTE')
      AND pg_get_function_result(p.oid) =
        'TABLE(technician_profile_id uuid, full_name text, bio text, service_area text, years_experience integer, service_radius_km integer, category_names text[], category_slugs text[])'
  )
  UNION ALL SELECT 'booking completed check',EXISTS (
    SELECT 1 FROM pg_constraint WHERE conrelid=to_regclass('public.bookings')
      AND contype='c' AND pg_get_constraintdef(oid) LIKE '%''completed''%')
  UNION ALL SELECT 'storage RLS and client privileges',EXISTS (
    SELECT 1 FROM pg_class WHERE oid=to_regclass('storage.objects') AND relrowsecurity
      AND has_table_privilege('authenticated',oid,'SELECT')
      AND has_table_privilege('authenticated',oid,'INSERT')
      AND has_table_privilege('authenticated',oid,'DELETE'))
  UNION ALL SELECT 'new relations available',NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['public.booking_reviews','public.booking_review_images',
      'private.review_eligible','public.review_published_order']) x WHERE to_regclass(x) IS NOT NULL)
  UNION ALL SELECT 'routine names available',NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname||'.'||p.proname IN (
      'private.review_lock',
      'private.review_storage_allowed',
      'private.review_payload',
      'public.get_booking_review',
      'public.prepare_booking_review',
      'public.remove_booking_review_image',
      'public.publish_booking_review',
      'public.get_technician_reviews',
      'public.get_customer_approved_technicians_v3'))
  UNION ALL SELECT 'review-images private, 5 MiB, exactly JPEG/PNG/WebP',EXISTS (
    SELECT 1 FROM storage.buckets
    WHERE id='review-images' AND name='review-images' AND public IS FALSE
      AND file_size_limit=5242880
      AND allowed_mime_types @> ARRAY['image/jpeg','image/png','image/webp']
      AND cardinality(allowed_mime_types)=3)
  UNION ALL SELECT 'storage policy names available',NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
      AND (policyname LIKE 'fm1022%' OR concat_ws(' ',qual,with_check) LIKE '%review-images%'))
)
SELECT label, CASE WHEN ok THEN 'PASS' ELSE 'FAIL' END AS result FROM checks
UNION ALL
SELECT 'storage.objects / '||policyname, 'REVIEW '||cmd||' '||roles::text||' '||
  concat_ws(' ',qual,with_check)
FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
ORDER BY 1;
