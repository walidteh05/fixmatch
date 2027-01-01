-- FixMatch 10.2.1 | Run the entire statement in the project SQL Editor.
-- Catalog metadata only, except for three bucket configurations.
-- Requires Supabase storage.buckets and catalog visibility. No application calls.
-- Policy hints and status literals are evidence of references, not proof of access.
WITH
expected AS (
  SELECT unnest(ARRAY['bookings','profiles','technician_profiles','booking_images',
                      'booking_reviews','booking_review_images']) AS name
),
relations AS (
  SELECT c.oid, n.nspname AS ns, c.relname AS name,
         format('%I.%I', n.nspname, c.relname) AS obj,
         c.relkind, c.relrowsecurity, c.relforcerowsecurity, c.relacl, c.relowner
  FROM pg_catalog.pg_class c
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
  WHERE c.relkind IN ('r','p','v','m','f')
    AND ((n.nspname = 'public' AND c.relname IN (SELECT name FROM expected))
      OR (n.nspname = 'storage' AND c.relname IN ('objects','buckets'))
      OR (n.nspname IN ('public','private') AND (
        c.relname ~* '(review|rating|stars)' OR EXISTS (
          SELECT 1 FROM pg_catalog.pg_attribute a
          WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
            AND a.attname ~* '(review|rating|stars)'
        )
      )))
),
cols AS (
  SELECT r.obj, a.attnum, a.attname, a.atttypid,
         format('%I %s%s', a.attname, pg_catalog.format_type(a.atttypid,a.atttypmod),
                CASE WHEN a.attnotnull THEN ' NOT NULL' ELSE '' END) AS spec
  FROM relations r JOIN pg_catalog.pg_attribute a ON a.attrelid = r.oid
  WHERE r.ns <> 'storage' AND a.attnum > 0 AND NOT a.attisdropped
    AND (r.name ~* '(review|rating|stars)' OR a.attname ~*
      '(^id$|_id$|status|role|state|completed|delet|redact|anonym|disabled|active|suspend|approv|name|review|rating|stars)')
),
pol AS (
  SELECT p.*, concat_ws(' ',p.qual,p.with_check) AS predicate
  FROM pg_catalog.pg_policies p
  JOIN relations r ON r.ns = p.schemaname AND r.name = p.tablename
),
wanted_rpc AS (
  SELECT unnest(ARRAY['get_booking_details','get_customer_booking_history',
    'get_customer_approved_technicians_v2','prepare_booking_review',
    'publish_booking_review','get_booking_review','get_technician_reviews']) AS name
),
routines AS (
  SELECT p.oid, n.nspname AS ns, p.proname AS name, p.prosecdef,
         p.proacl, p.proowner, p.pronargdefaults,
         format('%I.%I(%s)', n.nspname,p.proname,
                pg_catalog.pg_get_function_identity_arguments(p.oid)) AS signature
  FROM pg_catalog.pg_proc p
  JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname IN ('public','private') AND p.prokind IN ('f','p')
    AND (p.proname IN (SELECT name FROM wanted_rpc)
      OR p.proname ~* '(review|rating|stars|booking.*(access|redact|participant|owner)|can_.*(image|booking|object)|is_(admin|customer|technician)|get_customer_approved_technicians|account_delet)'
      OR p.proname IN ('transition_booking','reserve_chat_image','confirm_chat_image')
      OR EXISTS (SELECT 1 FROM pol WHERE strpos(predicate,p.proname::text || '(') > 0))
),
report AS (
  SELECT '01 relations' AS section, r.obj AS object_name,
         format('kind=%s RLS=%s forced=%s',r.relkind,r.relrowsecurity,r.relforcerowsecurity) AS detail
  FROM relations r
  UNION ALL
  SELECT '01 relations','public.' || e.name,'not found'
  FROM expected e WHERE NOT EXISTS (
    SELECT 1 FROM relations r WHERE r.ns='public' AND r.name=e.name)
  UNION ALL
  SELECT '02 columns',obj,string_agg(spec, ', ' ORDER BY attnum) FROM cols GROUP BY obj
  UNION ALL
  SELECT '03 enum',c.obj || '.' || c.attname,string_agg(e.enumlabel::text, ', ' ORDER BY e.enumsortorder)
  FROM cols c JOIN pg_catalog.pg_enum e ON e.enumtypid=c.atttypid
  GROUP BY c.obj,c.attname
  UNION ALL
  SELECT '04 constraints',r.obj || '.' || k.conname,
    CASE WHEN k.contype='c' THEN
      format('CHECK columns=%s known literals=%s validated=%s',
        (SELECT string_agg(a.attname::text,', ' ORDER BY a.attnum)
         FROM pg_catalog.pg_attribute a WHERE a.attrelid=r.oid AND a.attnum=ANY(k.conkey)),
        (SELECT string_agg(v,', ' ORDER BY v)
         FROM unnest(ARRAY['pending','awaiting_quote','quote_sent','accepted','in_progress',
           'completed','cancelled','rejected','approved','suspended','customer','technician',
           'draft','published']) AS labels(v)
         WHERE strpos(pg_catalog.pg_get_constraintdef(k.oid),quote_literal(v)) > 0),
        k.convalidated)
    ELSE pg_catalog.pg_get_constraintdef(k.oid) END
  FROM relations r JOIN pg_catalog.pg_constraint k ON k.conrelid=r.oid
  WHERE r.ns <> 'storage' AND k.contype IN ('p','f','u','c')
  UNION ALL
  SELECT '05 indexes',r.obj || '.' || ix.relname,
    format('unique=%s valid=%s partial=%s keys=%s',i.indisunique,i.indisvalid,i.indpred IS NOT NULL,
      (SELECT string_agg(coalesce(a.attname::text,'<expression>'),', ' ORDER BY key.pos)
       FROM unnest(i.indkey) WITH ORDINALITY AS key(num,pos)
       LEFT JOIN pg_catalog.pg_attribute a ON a.attrelid=r.oid AND a.attnum=key.num
       WHERE key.pos <= i.indnkeyatts))
  FROM relations r JOIN pg_catalog.pg_index i ON i.indrelid=r.oid
  JOIN pg_catalog.pg_class ix ON ix.oid=i.indexrelid
  WHERE r.ns <> 'storage'
  UNION ALL
  SELECT '06 triggers',r.obj || '.' || t.tgname,
    format('enabled=%s function=%s',t.tgenabled,t.tgfoid::regprocedure)
  FROM relations r JOIN pg_catalog.pg_trigger t ON t.tgrelid=r.oid
  WHERE r.ns <> 'storage' AND NOT t.tgisinternal
  UNION ALL
  SELECT '07 routines',f.signature,
    format('returns=%s security=%s optional_args=%s execute_acl=%s',
      pg_catalog.pg_get_function_result(f.oid),
      CASE WHEN f.prosecdef THEN 'DEFINER' ELSE 'INVOKER' END,f.pronargdefaults,
      (SELECT string_agg(CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE pg_catalog.pg_get_userbyid(x.grantee)::text END,
                         ', ' ORDER BY x.grantee)
       FROM pg_catalog.aclexplode(coalesce(f.proacl,pg_catalog.acldefault('f',f.proowner))) x
       WHERE x.privilege_type='EXECUTE'))
  FROM routines f
  UNION ALL
  SELECT '07 routines','public.' || w.name,'not found'
  FROM wanted_rpc w WHERE NOT EXISTS (
    SELECT 1 FROM routines f WHERE f.ns='public' AND f.name=w.name)
  UNION ALL
  SELECT '08 table ACL',r.obj,
    format('%s: %s',CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE pg_catalog.pg_get_userbyid(x.grantee)::text END,
           string_agg(x.privilege_type,', ' ORDER BY x.privilege_type))
  FROM relations r CROSS JOIN LATERAL
    pg_catalog.aclexplode(coalesce(r.relacl,pg_catalog.acldefault('r',r.relowner))) x
  WHERE x.grantee=0 OR pg_catalog.pg_get_userbyid(x.grantee) IN ('anon','authenticated','service_role')
  GROUP BY r.obj,x.grantee
  UNION ALL
  -- Include generic storage policies too. A broad policy can apply to a new bucket.
  SELECT '09 policies',format('%I.%I.%I',schemaname,tablename,policyname),
    format('%s %s roles=%s using=%s check=%s refs=%s',cmd,permissive,roles,
      qual IS NOT NULL,with_check IS NOT NULL,
      (SELECT string_agg(h,', ' ORDER BY h)
       FROM unnest(ARRAY['auth.uid','auth.role','private.','customer_profile_id',
            'technician_profile_id','pii_redacted_at','booking-images','chat-images','review-images']) AS hints(h)
       WHERE strpos(predicate,h)>0))
  FROM pol
  UNION ALL
  SELECT '10 buckets',b.id,
    CASE WHEN s.id IS NULL THEN 'not found'
      ELSE format('public=%s bytes=%s mime=%s',s.public,
        coalesce(s.file_size_limit::text,'unset'),coalesce(s.allowed_mime_types::text,'unset')) END
  FROM unnest(ARRAY['booking-images','chat-images','review-images']) AS b(id)
  LEFT JOIN storage.buckets s ON s.id=b.id
)
SELECT section,object_name,detail
FROM report
ORDER BY section,object_name,detail;
