-- FixMatch 10.2.2 draft. Owner SQL Editor, postgres, after dry run and policy review.
-- review-images is managed by the owner in Storage Dashboard. Re-run the revised dry run first.
-- Do not expose private/storage schemas through the Data API. Test with isolated accounts.
BEGIN;
SET LOCAL search_path = pg_catalog;
DO $guard$
DECLARE failures text;
BEGIN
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
SELECT string_agg(label,', ') INTO failures FROM checks WHERE ok IS NOT TRUE;
IF failures IS NOT NULL THEN RAISE EXCEPTION 'Review prerequisites: %',failures; END IF;
END;
$guard$;

CREATE TABLE public.booking_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id uuid NOT NULL UNIQUE REFERENCES public.bookings(id) ON DELETE RESTRICT,
  rating integer NOT NULL CONSTRAINT review_rating CHECK (rating BETWEEN 1 AND 5),
  comment text CONSTRAINT review_comment CHECK
    (comment=btrim(comment) AND char_length(comment) BETWEEN 1 AND 1000),
  status text NOT NULL DEFAULT 'draft',
  revision uuid NOT NULL DEFAULT gen_random_uuid(),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  published_at timestamptz,
  CONSTRAINT review_state CHECK (
    (status='draft' AND published_at IS NULL) OR
    (status='published' AND published_at IS NOT NULL AND published_at>=created_at))
);
CREATE INDEX review_published_order ON public.booking_reviews(published_at DESC,id DESC)
  WHERE status='published';

CREATE TABLE public.booking_review_images (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  review_id uuid NOT NULL REFERENCES public.booking_reviews(id) ON DELETE RESTRICT,
  image_order integer NOT NULL CONSTRAINT review_slot CHECK (image_order BETWEEN 1 AND 5),
  content_type text NOT NULL CONSTRAINT review_mime CHECK (content_type IN ('image/jpeg','image/png','image/webp')),
  size_bytes integer NOT NULL CONSTRAINT review_size CHECK (size_bytes BETWEEN 1 AND 5242880),
  object_path text NOT NULL UNIQUE,
  upload_status text NOT NULL DEFAULT 'pending' CONSTRAINT review_upload CHECK (upload_status IN ('pending','removing','uploaded')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE(review_id,image_order),
  CONSTRAINT review_path CHECK (object_path=review_id::text||'/'||id::text||
    CASE content_type WHEN 'image/jpeg' THEN '.jpg' WHEN 'image/png' THEN '.png' ELSE '.webp' END)
);
ALTER TABLE public.booking_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.booking_review_images ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.booking_reviews,public.booking_review_images FROM PUBLIC,anon,authenticated,service_role;

-- Shared live eligibility. Re-evaluate redaction and suspension on every read.
CREATE VIEW private.review_eligible AS
  SELECT b.id AS booking_id,b.customer_profile_id,b.technician_profile_id,
    CASE WHEN char_length(btrim(c.full_name))>=3 THEN left(btrim(c.full_name),2)||'***'
         ELSE 'ลูกค้า FixMatch' END AS masked_name
  FROM public.bookings b
  JOIN public.profiles c ON c.id=b.customer_profile_id AND c.role='customer'
  JOIN public.profiles t ON t.id=b.technician_profile_id AND t.role='technician'
  JOIN public.technician_profiles tp ON tp.profile_id=t.id AND tp.status='approved'
  WHERE b.status='completed' AND b.pii_redacted_at IS NULL AND c.id<>t.id;
REVOKE ALL ON private.review_eligible FROM PUBLIC,anon,authenticated,service_role;

-- Serialize changes per booking, including the first submission before a review exists.
CREATE FUNCTION private.review_lock(p_booking_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
BEGIN
  PERFORM 1 FROM public.bookings b
  JOIN public.profiles c ON c.id=b.customer_profile_id AND c.role='customer'
  JOIN public.profiles t ON t.id=b.technician_profile_id AND t.role='technician'
  JOIN public.technician_profiles tp ON tp.profile_id=t.id AND tp.status='approved'
  WHERE b.id=p_booking_id AND b.customer_profile_id=auth.uid() AND c.id<>t.id
    AND b.status='completed' AND b.pii_redacted_at IS NULL
  FOR UPDATE OF b FOR SHARE OF c,t,tp;
  IF NOT FOUND THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
END;
$fn$;

-- Publication checks metadata, not file bytes. Strip EXIF/GPS before upload,
-- warn about visible PII and use trusted decoding/re-encoding for content assurance.
CREATE FUNCTION private.review_storage_allowed(p_path text,p_action text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
DECLARE actor uuid:=auth.uid();
BEGIN
  IF actor IS NULL THEN RETURN false; END IF;
  IF p_action IN ('insert','delete') THEN
    -- Serialize with manifest changes. Lock the reservation too, so a removed slot cannot be reused.
    PERFORM 1 FROM public.booking_reviews r
    JOIN public.booking_review_images i ON i.review_id=r.id
    JOIN private.review_eligible e ON e.booking_id=r.booking_id
    WHERE i.object_path=p_path AND r.status='draft' AND e.customer_profile_id=actor
      AND ((p_action='insert' AND i.upload_status='pending')
        OR (p_action='delete' AND i.upload_status='removing'))
    FOR SHARE OF r,i;
    RETURN FOUND;
  END IF;
  IF p_action IS DISTINCT FROM 'read' THEN RETURN false; END IF;
  RETURN EXISTS (
    SELECT 1 FROM public.booking_reviews r
    JOIN public.booking_review_images i ON i.review_id=r.id
    JOIN private.review_eligible e ON e.booking_id=r.booking_id
    WHERE i.object_path=p_path AND (
      (r.status='draft' AND e.customer_profile_id=actor) OR
      (r.status='published' AND i.upload_status='uploaded' AND
       (e.technician_profile_id=actor OR EXISTS (
         SELECT 1 FROM public.profiles a WHERE a.id=actor AND a.role='customer')))));
END;
$fn$;

CREATE POLICY fm1022_read ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id='review-images' AND private.review_storage_allowed(name,'read'));
CREATE POLICY fm1022_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id='review-images' AND private.review_storage_allowed(name,'insert'));
-- Restrictive gates keep other permissive policies from widening this bucket.
CREATE POLICY fm1022_read_gate ON storage.objects AS RESTRICTIVE FOR SELECT TO public
  USING (CASE WHEN bucket_id='review-images' THEN
    CASE WHEN current_user='authenticated' THEN private.review_storage_allowed(name,'read') ELSE false END
    ELSE true END);
CREATE POLICY fm1022_insert_gate ON storage.objects AS RESTRICTIVE FOR INSERT TO public
  WITH CHECK (CASE WHEN bucket_id='review-images' THEN
    CASE WHEN current_user='authenticated' THEN private.review_storage_allowed(name,'insert') ELSE false END
    ELSE true END);
CREATE POLICY fm1022_no_overwrite ON storage.objects AS RESTRICTIVE FOR UPDATE TO public
  USING (bucket_id IS DISTINCT FROM 'review-images') WITH CHECK (bucket_id IS DISTINCT FROM 'review-images');
-- Storage remove needs SELECT plus DELETE. Only the exact path marked by its owner is removable.
CREATE POLICY fm1022_delete ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id='review-images' AND private.review_storage_allowed(name,'delete'));
CREATE POLICY fm1022_delete_gate ON storage.objects AS RESTRICTIVE FOR DELETE TO public
  USING (CASE WHEN bucket_id='review-images' THEN
    CASE WHEN current_user='authenticated' THEN private.review_storage_allowed(name,'delete') ELSE false END
    ELSE true END);

-- Viewer JSON: {review_id,rating,comment,published_at,reviewer_name,images:[{image_order,object_path}]}.
-- Owner also gets status, revision and image content_type,size_bytes,upload_status,stored.
-- stored indicates existence only. Pending becomes uploaded at publication.
CREATE FUNCTION private.review_payload(p_id uuid,p_owner boolean) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
  SELECT jsonb_build_object('review_id',r.id,'rating',r.rating,'comment',r.comment,
    'published_at',r.published_at,'reviewer_name',e.masked_name,
    'images',coalesce((
      SELECT jsonb_agg(jsonb_build_object('image_order',i.image_order,'object_path',i.object_path)
        || CASE WHEN p_owner THEN jsonb_build_object('content_type',i.content_type,
           'size_bytes',i.size_bytes,'upload_status',i.upload_status,
           'stored',EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='review-images' AND o.name=i.object_path))
           ELSE '{}'::jsonb END ORDER BY i.image_order)
      FROM public.booking_review_images i WHERE i.review_id=r.id
        AND (p_owner OR i.upload_status='uploaded')), '[]'::jsonb))
    || CASE WHEN p_owner THEN jsonb_build_object('status',r.status,'revision',r.revision) ELSE '{}'::jsonb END
  FROM public.booking_reviews r JOIN private.review_eligible e ON e.booking_id=r.booking_id
  WHERE r.id=p_id AND (r.status='published' OR p_owner)
$fn$;

-- Owner: draft or published. Assigned technician: published only. Absent/ineligible => null.
CREATE FUNCTION public.get_booking_review(p_booking_id uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
  SELECT private.review_payload(r.id,e.customer_profile_id=auth.uid())
  FROM public.booking_reviews r JOIN private.review_eligible e ON e.booking_id=r.booking_id
  WHERE r.booking_id=p_booking_id AND (e.customer_profile_id=auth.uid()
    OR (e.technician_profile_id=auth.uid() AND r.status='published'))
$fn$;

-- Flutter: remove/replace one draft image at a time, including after partial uploads.
-- 1. Stop uploads for this path. Use get_booking_review(p_booking_id) for current owner JSON.
-- 2. Call remove_booking_review_image(p_booking_id,p_revision,p_object_path) using that exact
--    revision and returned bucket-relative path. Save the returned owner JSON. If the path
--    is absent, cleanup is complete. An empty reservation takes only this call.
-- 3. While the path is 'removing' and stored=true, use the owner's authenticated client:
--    await supabase.storage.from('review-images').remove([objectPath]);
-- 4. Repeat the RPC with the NEW revision and the same path. Only the database can confirm
--    absence. On timeout, failed remove, stale revision or restart, reload get_booking_review.
--    Resume step 3 if still stored, step 4 if removing but absent. Never target a new path
--    by slot number on retry. If still pending, recheck user intent before starting again.
-- 5. For replacement, prepare the full manifest using the latest revision after cleanup,
--    even for same-size/same-MIME replacements. Upload only missing pending paths with
--    upsert=false. Publish with the latest revision after all uploads and removals finish.
CREATE FUNCTION public.remove_booking_review_image(
  p_booking_id uuid,p_revision uuid,p_object_path text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
DECLARE
  r public.booking_reviews%ROWTYPE;
  img public.booking_review_images%ROWTYPE;
BEGIN
  PERFORM private.review_lock(p_booking_id);
  SELECT * INTO r FROM public.booking_reviews WHERE booking_id=p_booking_id FOR UPDATE;
  IF NOT FOUND OR r.status<>'draft' OR r.revision IS DISTINCT FROM p_revision THEN
    RAISE EXCEPTION 'Reload draft before removing photo' USING ERRCODE='P0001';
  END IF;
  SELECT * INTO img FROM public.booking_review_images
    WHERE review_id=r.id AND object_path=p_object_path FOR UPDATE;
  IF NOT FOUND OR img.upload_status NOT IN ('pending','removing') THEN
    RAISE EXCEPTION 'Reload draft photo' USING ERRCODE='P0001';
  END IF;

  -- Keep the reservation and its slot until Storage confirms absence. No object mutation here.
  IF EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='review-images' AND name=img.object_path) THEN
    IF img.upload_status='removing' THEN
      RETURN private.review_payload(r.id,true);
    END IF;
    UPDATE public.booking_review_images SET upload_status='removing' WHERE id=img.id;
  ELSE
    DELETE FROM public.booking_review_images WHERE id=img.id;
  END IF;
  UPDATE public.booking_reviews SET revision=gen_random_uuid() WHERE id=r.id;
  RETURN private.review_payload(r.id,true);
END;
$fn$;

-- Full desired p_images array (use [] without photos):
-- [{"image_order":1,"content_type":"image/jpeg","size_bytes":12345}].
-- First call p_revision=null. For edits pass the last returned revision.
-- Identical retries return current state. Keep a slot only for the same file.
-- Omit a slot to release it BEFORE upload. Remove then reserve again to change its file.
-- For stored photos finish remove_booking_review_image before changing the manifest.
CREATE FUNCTION public.prepare_booking_review(
  p_booking_id uuid,p_rating integer,p_comment text,p_images jsonb,p_revision uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
DECLARE
  r public.booking_reviews%ROWTYPE;
  body text:=nullif(regexp_replace(p_comment,'^[[:space:]]+|[[:space:]]+$','','g'),'');
  manifest jsonb;
  previous jsonb;
  img record;
  image_id uuid;
BEGIN
  PERFORM private.review_lock(p_booking_id);
  IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 OR char_length(body)>1000
     OR jsonb_typeof(p_images) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Invalid review' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(p_images)>5 OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_images) AS a(j)
    WHERE jsonb_typeof(j) IS DISTINCT FROM 'object'
       OR jsonb_typeof(j->'image_order') IS DISTINCT FROM 'number'
       OR jsonb_typeof(j->'size_bytes') IS DISTINCT FROM 'number'
       OR (j->>'image_order') !~ '^[1-5]$' OR (j->>'size_bytes') !~ '^[1-9][0-9]{0,6}$'
       OR coalesce(j->>'content_type','') NOT IN ('image/jpeg','image/png','image/webp')
       OR j - ARRAY['image_order','content_type','size_bytes'] <> '{}'::jsonb
  ) THEN RAISE EXCEPTION 'Invalid image manifest' USING ERRCODE='22023'; END IF;
  SELECT coalesce(jsonb_agg(j ORDER BY j->>'image_order'),'[]'::jsonb) INTO manifest
  FROM jsonb_array_elements(p_images) AS a(j);
  IF (SELECT count(DISTINCT j->>'image_order') FROM jsonb_array_elements(manifest) AS a(j))
     <> jsonb_array_length(manifest) OR EXISTS (
       SELECT 1 FROM jsonb_array_elements(manifest) AS a(j) WHERE (j->>'size_bytes')::integer>5242880
     ) THEN RAISE EXCEPTION 'Invalid slot or size' USING ERRCODE='22023'; END IF;

  SELECT * INTO r FROM public.booking_reviews WHERE booking_id=p_booking_id FOR UPDATE;
  IF NOT FOUND THEN
    IF p_revision IS NOT NULL THEN RAISE EXCEPTION 'Reload review' USING ERRCODE='P0001'; END IF;
    INSERT INTO public.booking_reviews(booking_id,rating,comment)
    VALUES(p_booking_id,p_rating,body) RETURNING * INTO r;
  ELSE
    IF EXISTS (SELECT 1 FROM public.booking_review_images WHERE review_id=r.id AND upload_status='removing') THEN
      RAISE EXCEPTION 'Finish draft photo removal first' USING ERRCODE='P0001';
    END IF;
    SELECT coalesce(jsonb_agg(jsonb_build_object('image_order',image_order,
      'size_bytes',size_bytes,'content_type',content_type) ORDER BY image_order),'[]'::jsonb)
    INTO previous FROM public.booking_review_images WHERE review_id=r.id;
    IF r.rating=p_rating AND r.comment IS NOT DISTINCT FROM body AND previous=manifest THEN
      RETURN private.review_payload(r.id,true);
    END IF;
    IF r.status<>'draft' OR r.revision IS DISTINCT FROM p_revision THEN
      RAISE EXCEPTION 'Review changed or published' USING ERRCODE='P0001';
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.booking_review_images i
      WHERE i.review_id=r.id AND NOT EXISTS (
        SELECT 1 FROM jsonb_array_elements(manifest) AS a(j)
        WHERE (j->>'image_order')::integer=i.image_order AND (j->>'size_bytes')::integer=i.size_bytes
          AND j->>'content_type'=i.content_type)
      AND (i.upload_status<>'pending' OR EXISTS (
        SELECT 1 FROM storage.objects o WHERE o.bucket_id='review-images' AND o.name=i.object_path))
    ) THEN RAISE EXCEPTION 'Remove stored photo with remove_booking_review_image first' USING ERRCODE='P0001'; END IF;
    DELETE FROM public.booking_review_images i WHERE i.review_id=r.id AND i.upload_status='pending'
      AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(manifest) AS a(j)
        WHERE (j->>'image_order')::integer=i.image_order AND (j->>'size_bytes')::integer=i.size_bytes
          AND j->>'content_type'=i.content_type);
    UPDATE public.booking_reviews SET rating=p_rating,comment=body,revision=gen_random_uuid()
    WHERE id=r.id;
  END IF;
  FOR img IN SELECT * FROM jsonb_to_recordset(manifest)
    AS x(image_order integer,content_type text,size_bytes integer)
  LOOP
    image_id:=gen_random_uuid();
    INSERT INTO public.booking_review_images(id,review_id,image_order,content_type,size_bytes,object_path)
    VALUES(image_id,r.id,img.image_order,img.content_type,img.size_bytes,
      r.id::text||'/'||image_id::text||CASE img.content_type WHEN 'image/jpeg' THEN '.jpg'
        WHEN 'image/png' THEN '.png' ELSE '.webp' END)
    ON CONFLICT(review_id,image_order) DO NOTHING;
  END LOOP;
  RETURN private.review_payload(r.id,true);
END;
$fn$;

-- Send the revision from prepare/get. A lost success response can be retried unchanged.
CREATE FUNCTION public.publish_booking_review(p_booking_id uuid,p_revision uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $fn$
DECLARE r public.booking_reviews%ROWTYPE;
BEGIN
  PERFORM private.review_lock(p_booking_id);
  SELECT * INTO r FROM public.booking_reviews WHERE booking_id=p_booking_id FOR UPDATE;
  IF NOT FOUND OR r.revision IS DISTINCT FROM p_revision THEN
    RAISE EXCEPTION 'Reload review' USING ERRCODE='P0001';
  END IF;
  IF r.status='draft' THEN
    -- Even the current revision cannot publish between the two removal steps.
    IF EXISTS (SELECT 1 FROM public.booking_review_images WHERE review_id=r.id AND upload_status='removing') THEN
      RAISE EXCEPTION 'Finish draft photo removal first' USING ERRCODE='P0001';
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.booking_review_images i
      LEFT JOIN storage.objects o ON o.bucket_id='review-images' AND o.name=i.object_path
      WHERE i.review_id=r.id AND (o.name IS NULL
        OR lower(o.metadata->>'mimetype') IS DISTINCT FROM i.content_type
        OR coalesce(o.metadata->>'size',o.metadata->>'contentLength') IS DISTINCT FROM i.size_bytes::text)
    ) THEN RAISE EXCEPTION 'Missing photo or mismatched metadata' USING ERRCODE='P0001'; END IF;
    UPDATE public.booking_review_images SET upload_status='uploaded' WHERE review_id=r.id;
    UPDATE public.booking_reviews SET status='published',published_at=clock_timestamp() WHERE id=r.id;
  END IF;
  RETURN private.review_payload(r.id,true);
END;
$fn$;

-- Zero-based offset, limit 1..50. Returns {average_rating,review_count,reviews:[viewer JSON]}.
CREATE FUNCTION public.get_technician_reviews(p_technician_id uuid,p_limit integer DEFAULT 20,p_offset integer DEFAULT 0)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 OR p_offset IS NULL OR p_offset<0 THEN
    RAISE EXCEPTION 'Invalid page' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles a
    JOIN public.technician_profiles tp ON tp.profile_id=p_technician_id AND tp.status='approved'
    JOIN public.profiles t ON t.id=tp.profile_id AND t.role='technician'
    WHERE a.id=auth.uid() AND (a.role='customer' OR a.id=tp.profile_id)
  ) THEN RAISE EXCEPTION 'Reviews unavailable' USING ERRCODE='42501'; END IF;
  RETURN (
    WITH eligible AS (
      SELECT r.id,r.rating,r.published_at FROM public.booking_reviews r
      JOIN private.review_eligible e ON e.booking_id=r.booking_id
      WHERE e.technician_profile_id=p_technician_id AND r.status='published'
    ), page AS (
      SELECT * FROM eligible ORDER BY published_at DESC,id DESC LIMIT p_limit OFFSET p_offset
    )
    SELECT jsonb_build_object('average_rating',round(avg(rating),1),'review_count',count(*),
      'reviews',coalesce((SELECT jsonb_agg(private.review_payload(p.id,false)
        ORDER BY p.published_at DESC,p.id DESC) FROM page p),'[]'::jsonb))
    FROM eligible
  );
END;
$fn$;

-- Preserve v2's rows and order. Require matching definer, ACL and exact result shape above.
CREATE FUNCTION public.get_customer_approved_technicians_v3()
RETURNS TABLE(technician_profile_id uuid,full_name text,bio text,service_area text,
  years_experience integer,service_radius_km integer,category_names text[],category_slugs text[],
  average_rating numeric,review_count bigint)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $fn$
  WITH scores AS (
    SELECT e.technician_profile_id AS tech,round(avg(r.rating),1) AS score,count(*) AS n
    FROM public.booking_reviews r JOIN private.review_eligible e ON e.booking_id=r.booking_id
    WHERE r.status='published' GROUP BY e.technician_profile_id
  )
  SELECT v.technician_profile_id,v.full_name,v.bio,v.service_area,v.years_experience,
         v.service_radius_km,v.category_names,v.category_slugs,s.score,coalesce(s.n,0::bigint)
  FROM public.get_customer_approved_technicians_v2() WITH ORDINALITY AS v
  LEFT JOIN scores s ON s.tech=v.technician_profile_id
  WHERE EXISTS (SELECT 1 FROM public.profiles a WHERE a.id=auth.uid() AND a.role='customer')
  ORDER BY v.ordinality
$fn$;

REVOKE ALL ON FUNCTION private.review_lock(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION private.review_storage_allowed(text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION private.review_payload(uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_booking_review(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.prepare_booking_review(uuid,integer,text,jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.remove_booking_review_image(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.publish_booking_review(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_technician_reviews(uuid,integer,integer) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.get_customer_approved_technicians_v3() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION private.review_storage_allowed(text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_booking_review(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.prepare_booking_review(uuid,integer,text,jsonb,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.remove_booking_review_image(uuid,uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.publish_booking_review(uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_technician_reviews(uuid,integer,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_customer_approved_technicians_v3() TO authenticated;

COMMENT ON TABLE public.booking_reviews IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON TABLE public.booking_review_images IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON VIEW private.review_eligible IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION private.review_lock(uuid) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION private.review_storage_allowed(text,text) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION private.review_payload(uuid,boolean) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION public.get_booking_review(uuid) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION public.prepare_booking_review(uuid,integer,text,jsonb,uuid) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION public.remove_booking_review_image(uuid,uuid,text) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION public.publish_booking_review(uuid,uuid) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION public.get_technician_reviews(uuid,integer,integer) IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON FUNCTION public.get_customer_approved_technicians_v3() IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON POLICY fm1022_read ON storage.objects IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON POLICY fm1022_insert ON storage.objects IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON POLICY fm1022_read_gate ON storage.objects IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON POLICY fm1022_insert_gate ON storage.objects IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON POLICY fm1022_no_overwrite ON storage.objects IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON POLICY fm1022_delete ON storage.objects IS 'FixMatch 10.2.2 review draft v2';
COMMENT ON POLICY fm1022_delete_gate ON storage.objects IS 'FixMatch 10.2.2 review draft v2';
-- Refuse unexpected inherited client privileges or default grants to other roles.
DO $acl$
BEGIN
  IF EXISTS (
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
)
    SELECT 1 FROM owned o JOIN pg_class c ON o.kind='pg_class' AND o.object_id=c.oid
    CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
    WHERE a.grantee<>c.relowner
    UNION ALL
    SELECT 1 FROM owned o JOIN pg_proc p ON o.kind='pg_proc' AND o.object_id=p.oid
    CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
    WHERE (a.grantee<>p.proowner AND a.grantee<>'authenticated'::regrole::oid)
       OR has_function_privilege('anon',p.oid,'EXECUTE')
       OR (p.proname IN ('review_lock','review_payload') AND has_function_privilege('authenticated',p.oid,'EXECUTE'))
  ) THEN RAISE EXCEPTION 'Unexpected privileges on review objects'; END IF;
END;
$acl$;
COMMIT;
