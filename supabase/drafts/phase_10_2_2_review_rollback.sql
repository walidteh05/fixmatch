-- Emergency rollback ONLY for an unused installation. Pause uploads first.
-- The manually provisioned review-images bucket must remain in place.
-- Never delete storage catalog rows directly. No CASCADE, no user data cleanup.
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $guard$
BEGIN
  IF current_user<>'postgres' OR EXISTS (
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
    SELECT 1 FROM owned WHERE obj_description(object_id,kind) IS DISTINCT FROM 'FixMatch 10.2.2 review draft v2'
  ) THEN RAISE EXCEPTION 'Missing or foreign review objects. Stop for owner review.'; END IF;
  LOCK TABLE public.booking_reviews,public.booking_review_images IN ACCESS EXCLUSIVE MODE;
  IF EXISTS (SELECT 1 FROM pg_trigger WHERE NOT tgisinternal AND
       tgrelid IN ('public.booking_reviews'::regclass,'public.booking_review_images'::regclass))
     OR EXISTS (SELECT 1 FROM pg_policy WHERE
       polrelid IN ('public.booking_reviews'::regclass,'public.booking_review_images'::regclass)) THEN
    RAISE EXCEPTION 'Unexpected review dependencies. Stop for owner review.';
  END IF;
  IF EXISTS (SELECT 1 FROM public.booking_reviews)
     OR EXISTS (SELECT 1 FROM public.booking_review_images)
     OR EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='review-images') THEN
    RAISE EXCEPTION 'Reviews, reservations or objects exist. Rollback refused.';
  END IF;
END;
$guard$;
DROP POLICY fm1022_read ON storage.objects;
DROP POLICY fm1022_insert ON storage.objects;
DROP POLICY fm1022_read_gate ON storage.objects;
DROP POLICY fm1022_insert_gate ON storage.objects;
DROP POLICY fm1022_no_overwrite ON storage.objects;
DROP POLICY fm1022_delete ON storage.objects;
DROP POLICY fm1022_delete_gate ON storage.objects;
DROP FUNCTION public.get_customer_approved_technicians_v3();
DROP FUNCTION public.get_technician_reviews(uuid,integer,integer);
DROP FUNCTION public.publish_booking_review(uuid,uuid);
DROP FUNCTION public.remove_booking_review_image(uuid,uuid,text);
DROP FUNCTION public.prepare_booking_review(uuid,integer,text,jsonb,uuid);
DROP FUNCTION public.get_booking_review(uuid);
DROP FUNCTION private.review_payload(uuid,boolean);
DROP FUNCTION private.review_storage_allowed(text,text);
DROP FUNCTION private.review_lock(uuid);
DROP VIEW private.review_eligible;
DROP TABLE public.booking_review_images;
DROP TABLE public.booking_reviews;
COMMIT;
