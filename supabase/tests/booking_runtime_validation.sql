-- FixMatch Booking Migration runtime suite.
-- Run only against the disposable Local stack after explicit approval.
-- supabase test db wraps each file in a transaction; this file also rolls back.
BEGIN;
SELECT plan(3);

DO $fixture$
DECLARE
  v_ids uuid[] := ARRAY[
    '71000000-0000-4000-8000-000000000001'::uuid,
    '71000000-0000-4000-8000-000000000002'::uuid,
    '71000000-0000-4000-8000-000000000003'::uuid,
    '71000000-0000-4000-8000-000000000004'::uuid,
    '71000000-0000-4000-8000-000000000005'::uuid,
    '71000000-0000-4000-8000-000000000006'::uuid
  ];
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id = ANY(v_ids))
     OR EXISTS (SELECT 1 FROM auth.users WHERE email LIKE 'booking-runtime-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE slug IN (
       'booking-runtime-fixture','booking-runtime-inactive','booking-runtime-unoffered'))
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE id IN (
       '72000000-0000-4000-8000-000000000001'::uuid,
       '72000000-0000-4000-8000-000000000002'::uuid,
       '72000000-0000-4000-8000-000000000003'::uuid))
     OR EXISTS (SELECT 1 FROM public.addresses WHERE id IN (
       '73000000-0000-4000-8000-000000000001'::uuid,
       '73000000-0000-4000-8000-000000000002'::uuid,
       '73000000-0000-4000-8000-000000000005'::uuid,
       '73000000-0000-4000-8000-000000000006'::uuid))
     OR EXISTS (SELECT 1 FROM public.technician_service_categories
       WHERE technician_profile_id='71000000-0000-4000-8000-000000000002'
         AND category_id='72000000-0000-4000-8000-000000000001') THEN
    RAISE EXCEPTION 'Booking runtime fixture collision; no rows were changed';
  END IF;

  INSERT INTO auth.users (id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
  VALUES
    (v_ids[1], 'authenticated', 'authenticated', 'booking-runtime-customer@example.invalid', '', now(),
      '{"provider":"email","providers":["email"]}', '{"full_name":"Runtime Customer","role":"customer","phone":"0800000001"}'),
    (v_ids[2], 'authenticated', 'authenticated', 'booking-runtime-technician@example.invalid', '', now(),
      '{"provider":"email","providers":["email"]}', '{"full_name":"Runtime Technician","role":"technician","phone":"0800000002"}'),
    (v_ids[3], 'authenticated', 'authenticated', 'booking-runtime-outsider@example.invalid', '', now(),
      '{"provider":"email","providers":["email"]}', '{"full_name":"Runtime Outsider","role":"customer","phone":"0800000003"}'),
    (v_ids[4], 'authenticated', 'authenticated', 'booking-runtime-unapproved@example.invalid', '', now(),
      '{"provider":"email","providers":["email"]}', '{"full_name":"Runtime Unapproved","role":"technician","phone":"0800000004"}'),
    (v_ids[5], 'authenticated', 'authenticated', 'booking-runtime-delete-states@example.invalid', '', now(),
      '{"provider":"email","providers":["email"]}', '{"full_name":"Runtime Delete States","role":"customer","phone":"0800000005"}'),
    (v_ids[6], 'authenticated', 'authenticated', 'booking-runtime-delete-active@example.invalid', '', now(),
      '{"provider":"email","providers":["email"]}', '{"full_name":"Runtime Delete Active","role":"customer","phone":"0800000006"}');

  INSERT INTO public.service_categories (id, name, slug, is_active)
  VALUES ('72000000-0000-4000-8000-000000000001', 'Runtime Fixture', 'booking-runtime-fixture', true),
         ('72000000-0000-4000-8000-000000000002', 'Runtime Inactive Fixture', 'booking-runtime-inactive', false),
         ('72000000-0000-4000-8000-000000000003', 'Runtime Unoffered Fixture', 'booking-runtime-unoffered', true);
  UPDATE public.technician_profiles SET status = 'approved', approved_at = now()
  WHERE profile_id = v_ids[2];
  INSERT INTO public.technician_service_categories (technician_profile_id, category_id)
  VALUES (v_ids[2], '72000000-0000-4000-8000-000000000001');
  INSERT INTO public.addresses
    (id,user_id,label,recipient_name,phone,address_line,subdistrict,district,province,postal_code,latitude,longitude,is_default)
  VALUES
    ('73000000-0000-4000-8000-000000000001',v_ids[1],'Home','Customer One','0812345678','1 Test Road','Test Subdistrict','Test District','Test Province','10110',13.7563,100.5018,true),
    ('73000000-0000-4000-8000-000000000002',v_ids[3],'Home','Outsider One','0898765432','2 Test Road','Test Subdistrict','Test District','Test Province','10111',13.7500,100.5000,true),
    ('73000000-0000-4000-8000-000000000005',v_ids[5],'Delete States','Delete States','0800000005','5 Test Road','Test Subdistrict','Test District','Test Province','10115',13.7400,100.4900,true),
    ('73000000-0000-4000-8000-000000000006',v_ids[6],'Delete Active','Delete Active','0800000006','6 Test Road','Test Subdistrict','Test District','Test Province','10116',13.7300,100.4800,true);

  IF v_ids[1] = v_ids[2]
     OR NOT EXISTS (
       SELECT 1 FROM auth.users au
       JOIN public.profiles p ON p.id = au.id
       WHERE au.id = v_ids[1] AND p.role = 'customer'
     )
     OR NOT EXISTS (
       SELECT 1 FROM auth.users au
       JOIN public.profiles p ON p.id = au.id AND p.role = 'technician'
       JOIN public.technician_profiles tp ON tp.profile_id = p.id AND tp.status = 'approved'
       WHERE au.id = v_ids[2]
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.technician_service_categories link
       WHERE link.technician_profile_id = v_ids[2]
         AND link.category_id = '72000000-0000-4000-8000-000000000001'
     ) THEN
    RAISE EXCEPTION 'Fixture Auth/Profile/Technician identities or roles do not match';
  END IF;
 END;
$fixture$;
SELECT pass('synthetic auth users, profiles, category links, and addresses created');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','71000000-0000-4000-8000-000000000001',true);

DO $rpc_tests$
DECLARE
  v_customer constant uuid := '71000000-0000-4000-8000-000000000001';
  v_technician constant uuid := '71000000-0000-4000-8000-000000000002';
  v_outsider constant uuid := '71000000-0000-4000-8000-000000000003';
  v_unapproved constant uuid := '71000000-0000-4000-8000-000000000004';
  v_category constant uuid := '72000000-0000-4000-8000-000000000001';
  v_inactive constant uuid := '72000000-0000-4000-8000-000000000002';
  v_address constant uuid := '73000000-0000-4000-8000-000000000001';
  v_foreign_address constant uuid := '73000000-0000-4000-8000-000000000002';
  v_b0 uuid;
  v_b1 uuid;
  v_b2 uuid;
  v_b3 uuid;
  v_b4 uuid;
  v_result jsonb;
  v_count integer;
  v_expected_error boolean;
BEGIN
  IF current_user <> 'authenticated' THEN RAISE EXCEPTION 'RPC/RLS tests must run as authenticated'; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  IF auth.uid() IS DISTINCT FROM v_customer OR v_customer = v_technician THEN
    RAISE EXCEPTION 'Customer JWT identity does not match the fixture customer';
  END IF;
  IF NOT has_function_privilege(current_user,'public.create_booking(uuid,uuid,uuid,timestamptz,text)','EXECUTE')
     OR NOT has_function_privilege(current_user,'public.transition_booking(uuid,text,text)','EXECUTE')
     OR NOT has_function_privilege(current_user,'public.get_booking_details(uuid)','EXECUTE')
     OR has_function_privilege('anon','public.create_booking(uuid,uuid,uuid,timestamptz,text)','EXECUTE')
     OR has_function_privilege('service_role','public.create_booking(uuid,uuid,uuid,timestamptz,text)','EXECUTE')
     OR has_function_privilege('anon','public.transition_booking(uuid,text,text)','EXECUTE')
     OR has_function_privilege('service_role','public.transition_booking(uuid,text,text)','EXECUTE')
     OR has_function_privilege('anon','public.get_booking_details(uuid)','EXECUTE')
     OR has_function_privilege('service_role','public.get_booking_details(uuid)','EXECUTE')
     OR has_function_privilege('anon','public.booking_account_delete_redact()','EXECUTE')
     OR has_function_privilege('authenticated','public.booking_account_delete_redact()','EXECUTE')
     OR has_function_privilege('service_role','public.booking_account_delete_redact()','EXECUTE') THEN
    RAISE EXCEPTION 'RPC effective EXECUTE grants do not match expected roles';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc p
    CROSS JOIN LATERAL pg_catalog.aclexplode(COALESCE(p.proacl,pg_catalog.acldefault('f',p.proowner))) a
    WHERE p.oid IN (
      'public.create_booking(uuid,uuid,uuid,timestamptz,text)'::regprocedure,
      'public.transition_booking(uuid,text,text)'::regprocedure,
      'public.get_booking_details(uuid)'::regprocedure,
      'public.booking_account_delete_redact()'::regprocedure
    ) AND a.grantee=0 AND a.privilege_type='EXECUTE'
  ) THEN RAISE EXCEPTION 'PUBLIC has EXECUTE on a booking function'; END IF;
  IF has_table_privilege(current_user,'public.bookings','INSERT')
     OR has_table_privilege(current_user,'public.bookings','UPDATE')
     OR has_table_privilege(current_user,'public.bookings','DELETE')
     OR NOT has_column_privilege(current_user,'public.bookings','id','SELECT')
     OR has_column_privilege(current_user,'public.bookings','problem_description','SELECT') THEN
    RAISE EXCEPTION 'effective table/column privileges do not match expected grants';
  END IF;

  v_b0 := public.create_booking(v_technician,v_category,v_address,now()+interval '1 day','valid runtime booking');
  SELECT count(*) INTO v_count FROM public.bookings WHERE id=v_b0;
  IF v_count <> 1 THEN RAISE EXCEPTION 'participant RLS did not expose own booking'; END IF;
  v_result := public.get_booking_details(v_b0);
  IF v_result #>> '{address,phone}' <> '0812345678' THEN RAISE EXCEPTION 'customer address/phone missing'; END IF;

  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  v_result := public.get_booking_details(v_b0);
  IF v_result->'address' <> 'null'::jsonb THEN RAISE EXCEPTION 'pending booking exposed technician address'; END IF;
  SELECT count(*) INTO v_count FROM public.bookings WHERE id=v_b0;
  IF v_count <> 1 THEN RAISE EXCEPTION 'assigned technician RLS visibility failed'; END IF;
  v_expected_error := false;
  BEGIN
    PERFORM public.transition_booking(v_b0,'cancelled','other');
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true;
  END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'technician cancel should be rejected'; END IF;

  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  v_expected_error := false;
  BEGIN
    PERFORM public.transition_booking(v_b0,'accepted',NULL);
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true;
  END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'customer accept should be rejected'; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  PERFORM public.transition_booking(v_b0,'accepted',NULL);
  v_result := public.get_booking_details(v_b0);
  IF v_result #>> '{address,phone}' <> '0812345678' THEN RAISE EXCEPTION 'accepted booking did not expose assigned address'; END IF;
  PERFORM public.transition_booking(v_b0,'in_progress',NULL);
  PERFORM public.transition_booking(v_b0,'completed',NULL);

  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  IF auth.uid() IS DISTINCT FROM v_customer THEN RAISE EXCEPTION 'Customer JWT claim was not restored before v_b1'; END IF;
  v_b1 := public.create_booking(v_technician,v_category,v_address,now()+interval '2 days','reject path');
  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  IF auth.uid() IS DISTINCT FROM v_technician THEN RAISE EXCEPTION 'Technician JWT claim was not applied'; END IF;
  PERFORM public.transition_booking(v_b1,'rejected','unavailable');
  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  IF auth.uid() IS DISTINCT FROM v_customer THEN RAISE EXCEPTION 'Customer JWT claim was not restored before create_booking'; END IF;
  v_b2 := public.create_booking(v_technician,v_category,v_address,now()+interval '3 days','pending cancel path');
  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  IF auth.uid() IS DISTINCT FROM v_customer THEN RAISE EXCEPTION 'Customer JWT claim was not applied before v_b3'; END IF;
  PERFORM public.transition_booking(v_b2,'cancelled','customer_request');
  v_b3 := public.create_booking(v_technician,v_category,v_address,now()+interval '4 days','accepted cancel path');
  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  PERFORM public.transition_booking(v_b3,'accepted',NULL);
  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  IF auth.uid() IS DISTINCT FROM v_customer THEN RAISE EXCEPTION 'Customer JWT claim was not restored before v_b4'; END IF;
  PERFORM public.transition_booking(v_b3,'cancelled','other');
  v_b4 := public.create_booking(v_technician,v_category,v_address,now()+interval '5 days','invalid transition path');

  PERFORM set_config('request.jwt.claim.sub',v_outsider::text,true);
  SELECT count(*) INTO v_count FROM public.bookings WHERE id=v_b4;
  IF v_count <> 0 THEN RAISE EXCEPTION 'RLS exposed a nonparticipant booking'; END IF;
  v_expected_error := false;
  BEGIN
    PERFORM public.get_booking_details(v_b4);
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true;
  END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'nonparticipant details access should be rejected'; END IF;

  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,v_category,v_address,now()-interval '1 day','past');
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'past scheduled_at should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,v_category,v_address,now()+interval '1 day','   ');
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'blank problem description should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_customer,v_category,v_address,now()+interval '1 day','self');
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'self booking should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_unapproved,v_category,v_address,now()+interval '1 day','unapproved');
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'unapproved technician should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,v_inactive,v_address,now()+interval '1 day','inactive category');
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'inactive category should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,'72000000-0000-4000-8000-000000000003',v_address,now()+interval '1 day','unoffered category');
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'category not offered by technician should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,v_category,v_foreign_address,now()+interval '1 day','foreign address');
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'foreign address should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,v_inactive,v_address,NULL,'missing time');
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'missing required input should be rejected'; END IF;
  PERFORM set_config('request.jwt.claim.sub','',true);
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,v_category,v_address,now()+interval '1 day','unauthenticated');
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'unauthenticated create should be rejected'; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  v_expected_error := false;
  BEGIN PERFORM public.create_booking(v_technician,v_category,v_address,now()+interval '1 day','technician cannot create');
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'technician create_booking should be rejected'; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  v_expected_error := false;
  BEGIN PERFORM public.transition_booking(v_b4,'completed',NULL);
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'pending to completed should be rejected'; END IF;
  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  v_expected_error := false;
  BEGIN PERFORM public.transition_booking(v_b4,'rejected','not_a_reason');
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'invalid rejection reason should be rejected'; END IF;
  v_expected_error := false;
  BEGIN PERFORM public.transition_booking(v_b4,'not_a_status',NULL);
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'unsupported target status should be rejected'; END IF;

  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  PERFORM public.transition_booking(v_b4,'accepted',NULL);
  PERFORM public.transition_booking(v_b4,'in_progress',NULL);
  PERFORM set_config('request.jwt.claim.sub',v_customer::text,true);
  v_expected_error := false;
  BEGIN
    PERFORM public.transition_booking(v_b4,'cancelled','customer_request');
  EXCEPTION WHEN SQLSTATE '42501' THEN v_expected_error := true; END;
  IF NOT v_expected_error
     OR NOT EXISTS (SELECT 1 FROM public.bookings
       WHERE id=v_b4 AND status='in_progress' AND cancelled_at IS NULL) THEN
    RAISE EXCEPTION 'customer cancellation after work started must be rejected without mutation';
  END IF;
 END;
$rpc_tests$;
RESET ROLE;
SELECT pass('create_booking, transitions, details, address visibility, RLS, and effective RPC permissions');

DO $deletion_and_fk_tests$
DECLARE
  v_del_customer constant uuid := '71000000-0000-4000-8000-000000000005';
  v_active_customer constant uuid := '71000000-0000-4000-8000-000000000006';
  v_technician constant uuid := '71000000-0000-4000-8000-000000000002';
  v_category constant uuid := '72000000-0000-4000-8000-000000000001';
  v_address constant uuid := '73000000-0000-4000-8000-000000000005';
  v_active_address constant uuid := '73000000-0000-4000-8000-000000000006';
  v_ids uuid[] := ARRAY[]::uuid[];
  v_id uuid;
  v_expected_error boolean;
  v_status text;
  v_index integer := 0;
  v_scheduled timestamptz;
BEGIN
  -- Account deletion coverage: each deletable status. In-progress is tested separately below.
  PERFORM set_config('request.jwt.claim.sub',v_del_customer::text,true);
  IF auth.uid() IS DISTINCT FROM v_del_customer THEN RAISE EXCEPTION 'Delete-status fixture customer JWT claim mismatch'; END IF;
  FOR v_status IN SELECT unnest(ARRAY['pending','accepted','rejected','cancelled','completed']) LOOP
    v_index := v_index + 1;
    v_scheduled := now() + make_interval(days => 10 + v_index);
    v_id := public.create_booking(v_technician,v_category,v_address,v_scheduled,'delete status '||v_status);
    IF v_status IN ('accepted','completed') THEN
      PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
      PERFORM public.transition_booking(v_id,'accepted',NULL);
    END IF;
    IF v_status = 'rejected' THEN
      PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
      PERFORM public.transition_booking(v_id,'rejected','other');
    ELSIF v_status = 'cancelled' THEN
      PERFORM public.transition_booking(v_id,'cancelled','other');
    ELSIF v_status = 'completed' THEN
      PERFORM public.transition_booking(v_id,'in_progress',NULL);
      PERFORM public.transition_booking(v_id,'completed',NULL);
    END IF;
    v_ids := array_append(v_ids,v_id);
    PERFORM set_config('request.jwt.claim.sub',v_del_customer::text,true);
    IF auth.uid() IS DISTINCT FROM v_del_customer THEN RAISE EXCEPTION 'Delete-status customer claim was not restored'; END IF;
  END LOOP;

  DELETE FROM auth.users WHERE id=v_del_customer;
  IF FOUND THEN NULL; ELSE RAISE EXCEPTION 'fixture user for all-status delete was not deleted'; END IF;
  IF (SELECT count(*) FROM public.bookings WHERE id=ANY(v_ids)) <> 5 THEN
    RAISE EXCEPTION 'account deletion unexpectedly removed or lost a fixture booking';
  END IF;
  IF EXISTS (
    SELECT 1 FROM unnest(v_ids) WITH ORDINALITY x(id,n)
    JOIN public.bookings b ON b.id=x.id
    WHERE (x.n IN (1,2) AND (b.status <> 'cancelled' OR b.cancellation_reason_code <> 'account_deleted'))
       OR (x.n=3 AND b.status <> 'rejected')
       OR (x.n=4 AND b.status <> 'cancelled')
       OR (x.n=5 AND b.status <> 'completed')
       OR b.pii_redacted_at IS NULL OR b.problem_description IS NOT NULL
       OR b.address_phone_snapshot IS NOT NULL OR b.customer_profile_id IS NOT NULL
  ) THEN RAISE EXCEPTION 'account deletion status/redaction result mismatch'; END IF;

  -- Deletion blocked by an in-progress booking must leave both user and booking intact.
  PERFORM set_config('request.jwt.claim.sub',v_active_customer::text,true);
  IF auth.uid() IS DISTINCT FROM v_active_customer THEN RAISE EXCEPTION 'In-progress fixture customer JWT claim mismatch'; END IF;
  v_id := public.create_booking(v_technician,v_category,v_active_address,now()+interval '30 days','in progress delete guard');
  PERFORM set_config('request.jwt.claim.sub',v_technician::text,true);
  PERFORM public.transition_booking(v_id,'accepted',NULL);
  PERFORM public.transition_booking(v_id,'in_progress',NULL);
  v_expected_error := false;
  BEGIN
    DELETE FROM auth.users WHERE id=v_active_customer;
  EXCEPTION WHEN SQLSTATE '23514' THEN v_expected_error := true;
  END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'delete with in-progress booking should fail'; END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id=v_active_customer)
     OR NOT EXISTS (SELECT 1 FROM public.bookings WHERE id=v_id AND status='in_progress'
       AND pii_redacted_at IS NULL AND customer_profile_id=v_active_customer) THEN
    RAISE EXCEPTION 'blocked account delete was not atomic';
  END IF;

  -- Address FK SET NULL preserves immutable snapshot fields.
  DELETE FROM public.addresses WHERE id=v_active_address;
  IF NOT EXISTS (SELECT 1 FROM public.bookings WHERE id=v_id AND address_id IS NULL
      AND address_phone_snapshot='0800000006' AND pii_redacted_at IS NULL) THEN
    RAISE EXCEPTION 'address FK did not SET NULL while preserving snapshot';
  END IF;

  -- Technician profile and category FKs are RESTRICT.
  v_expected_error := false;
  BEGIN DELETE FROM public.technician_profiles WHERE profile_id=v_technician;
  EXCEPTION WHEN foreign_key_violation THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'technician profile delete should be RESTRICTed'; END IF;
  DELETE FROM public.technician_service_categories
    WHERE technician_profile_id=v_technician AND category_id=v_category;
  v_expected_error := false;
  BEGIN DELETE FROM public.service_categories WHERE id=v_category;
  EXCEPTION WHEN foreign_key_violation THEN v_expected_error := true; END;
  IF NOT v_expected_error THEN RAISE EXCEPTION 'category delete should be RESTRICTed'; END IF;
 END;
$deletion_and_fk_tests$;
SELECT pass('account deletion across statuses, in-progress atomic rejection, and FK behavior');

SELECT * FROM finish();
ROLLBACK;
