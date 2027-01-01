-- Structural checks only. No application RPC calls or user rows.
-- Separately test owner/other customer/assigned and unrelated technicians/anon;
-- suspended and redacted accounts, duplicate and concurrent prepares, stale revision,
-- failed uploads, MIME mismatch, signed URLs, publication retries and v2/v3 parity.
-- With two clients, race removal against publish and upload. Test Storage API removal,
-- timeout/resume before and after physical deletion, same-slot replacement with a new path,
-- and denial of unmarked, foreign, published and stale-path deletes.
WITH owned(kind,identity,object_id) AS (
  SELECT 'pg_class',obj,to_regclass(obj)::oid FROM unnest(ARRAY[
    'public.booking_reviews','public.booking_review_images','private.review_eligible']) AS a(obj)
  UNION ALL
  SELECT 'pg_proc',fn,to_regprocedure(fn)::oid FROM unnest(ARRAY[
    'private.review_lock(uuid)',
    'private.review_storage_allowed(text,text)',
    'private.review_payload(uuid,boolean)',
    'public.get_booking_review(uuid)',
    'public.prepare_booking_review(uuid,integer,text,jsonb,uuid)',
    'public.remove_booking_review_image(uuid,uuid,text)',
    'public.publish_booking_review(uuid,uuid)',
    'public.get_technician_reviews(uuid,integer,integer)',
    'public.get_customer_approved_technicians_v3()']) AS a(fn)
  UNION ALL
  SELECT 'pg_policy',pol,p.oid FROM unnest(ARRAY['fm1022_read','fm1022_insert','fm1022_read_gate','fm1022_insert_gate','fm1022_no_overwrite','fm1022_delete','fm1022_delete_gate']) AS a(pol)
  LEFT JOIN pg_policy p ON p.polrelid=to_regclass('storage.objects') AND p.polname=pol
),
tables AS (
  SELECT c.* FROM pg_class c JOIN owned o ON o.kind='pg_class' AND o.object_id=c.oid
), routines AS (
  SELECT p.*,o.identity AS sig FROM pg_proc p JOIN owned o ON o.kind='pg_proc' AND o.object_id=p.oid
), checks(label,ok) AS (
  SELECT '01 installation markers',count(*)=19 AND bool_and(
    obj_description(object_id,kind) IS NOT DISTINCT FROM 'FixMatch 10.2.2 review draft v2') FROM owned
  UNION ALL SELECT '02 RLS',count(*)=2 AND bool_and(relrowsecurity)
    FROM tables WHERE relkind='r'
  UNION ALL SELECT '03 tables and private view owner-only',count(*)=3 AND NOT EXISTS (
    SELECT 1 FROM tables t CROSS JOIN LATERAL aclexplode(coalesce(t.relacl,acldefault('r',t.relowner))) a
    WHERE a.grantee<>t.relowner) FROM tables
  UNION ALL SELECT '04 required checks',count(*)=8 AND bool_and(k.convalidated)
    FROM pg_constraint k JOIN tables t ON t.oid=k.conrelid
    WHERE k.contype='c' AND k.conname IN ('review_rating','review_comment','review_state',
      'review_slot','review_size','review_mime','review_path','review_upload')
  UNION ALL SELECT '05 primary, unique and foreign keys',count(*) FILTER (WHERE k.contype='p')=2
    AND count(*) FILTER (WHERE k.contype='u' AND pg_get_constraintdef(k.oid) IN
      ('UNIQUE (booking_id)','UNIQUE (object_path)','UNIQUE (review_id, image_order)'))=3
    AND count(*) FILTER (WHERE k.contype='f' AND k.confdeltype='r' AND k.convalidated AND
      ((t.relname='booking_reviews' AND k.confrelid=to_regclass('public.bookings')) OR
       (t.relname='booking_review_images' AND k.confrelid=to_regclass('public.booking_reviews'))))=2
    FROM pg_constraint k JOIN tables t ON t.oid=k.conrelid
  UNION ALL SELECT '06 valid indexes',count(*) FILTER (WHERE i.indisunique)=5
    AND bool_and(i.indisvalid AND i.indisready)
    AND count(*) FILTER (WHERE i.indexrelid=to_regclass('public.review_published_order') AND i.indpred IS NOT NULL)=1
    FROM pg_index i JOIN tables t ON t.oid=i.indrelid
  UNION ALL SELECT '07 definer signatures and search path',count(*)=9 AND
    bool_and(prosecdef AND pg_get_userbyid(proowner)='postgres'
      AND coalesce('search_path=pg_catalog'=ANY(proconfig),false)) FROM routines
  UNION ALL SELECT '08 execute boundaries',count(*)=9 AND
    bool_and(NOT has_function_privilege('anon',oid,'EXECUTE') AND
      has_function_privilege('authenticated',oid,'EXECUTE')=
        (sig LIKE 'public.%' OR sig='private.review_storage_allowed(text,text)'))
    AND NOT EXISTS (
      SELECT 1 FROM routines f CROSS JOIN LATERAL aclexplode(coalesce(f.proacl,acldefault('f',f.proowner))) a
      WHERE a.grantee<>f.proowner AND (a.grantee=0 OR pg_get_userbyid(a.grantee)<>'authenticated' OR a.is_grantable))
    FROM routines
  UNION ALL SELECT '09 private bucket',EXISTS (
    SELECT 1 FROM storage.buckets
    WHERE id='review-images' AND name='review-images' AND public IS FALSE
      AND file_size_limit=5242880
      AND allowed_mime_types @> ARRAY['image/jpeg','image/png','image/webp']
      AND cardinality(allowed_mime_types)=3)
  UNION ALL SELECT '10 storage policies',count(*)=7 AND bool_and(
    c.relrowsecurity AND p.polcmd=CASE
      WHEN p.polname LIKE 'fm1022_read%' THEN 'r' WHEN p.polname LIKE 'fm1022_insert%' THEN 'a'
      WHEN p.polname='fm1022_no_overwrite' THEN 'w' ELSE 'd' END::"char"
    AND p.polpermissive=(p.polname IN ('fm1022_read','fm1022_insert','fm1022_delete'))
    AND p.polroles=CASE WHEN p.polpermissive THEN ARRAY['authenticated'::regrole::oid] ELSE ARRAY[0::oid] END
    AND concat_ws(' ',pg_get_expr(p.polqual,p.polrelid),pg_get_expr(p.polwithcheck,p.polrelid)) LIKE '%review-images%'
    AND (p.polcmd<>'d' OR (pg_get_expr(p.polqual,p.polrelid) LIKE '%review_storage_allowed%'
      AND pg_get_expr(p.polqual,p.polrelid) LIKE '%''delete''%')))
    FROM pg_policy p JOIN owned o ON o.kind='pg_policy' AND p.oid=o.object_id
    JOIN pg_class c ON c.oid=p.polrelid
  UNION ALL SELECT '11 v2 preserved',EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    WHERE p.oid=to_regprocedure('public.get_customer_approved_technicians_v2()')
      AND p.prosecdef AND p.proretset AND p.provolatile IN ('s','i')
      AND p.proowner=(SELECT oid FROM pg_roles WHERE rolname='postgres')
      AND has_function_privilege('authenticated',p.oid,'EXECUTE')
      AND pg_get_function_result(p.oid) =
        'TABLE(technician_profile_id uuid, full_name text, bio text, service_area text, years_experience integer, service_radius_km integer, category_names text[], category_slugs text[])'
  )
  UNION ALL SELECT '12 storage API privileges',EXISTS (
    SELECT 1 FROM pg_class WHERE oid=to_regclass('storage.objects') AND relrowsecurity
      AND has_table_privilege('authenticated',oid,'SELECT')
      AND has_table_privilege('authenticated',oid,'INSERT')
      AND has_table_privilege('authenticated',oid,'DELETE'))
  UNION ALL SELECT '13 removal state',EXISTS (
    SELECT 1 FROM pg_constraint WHERE conrelid=to_regclass('public.booking_review_images')
      AND conname='review_upload' AND convalidated AND contype='c'
      AND pg_get_constraintdef(oid) LIKE '%''removing''%')
)
SELECT label,CASE WHEN ok THEN 'PASS' ELSE 'FAIL' END AS result FROM checks ORDER BY label;
