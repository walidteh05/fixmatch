-- Persistent, synthetic-only fixture setup for the four two-session races.
-- This file is exactly one SQL statement so `supabase db query --file` can run it.
DO $setup$
DECLARE
  v_users uuid[] := ARRAY[
    '91000000-0000-4000-8000-000000000001'::uuid,
    '91000000-0000-4000-8000-000000000002'::uuid,
    '91000000-0000-4000-8000-000000000003'::uuid,
    '91000000-0000-4000-8000-000000000004'::uuid
  ];
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id=ANY(v_users))
     OR EXISTS (SELECT 1 FROM auth.users WHERE email LIKE 'booking-concurrency-v2-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.profiles WHERE id=ANY(v_users))
     OR EXISTS (SELECT 1 FROM public.technician_profiles WHERE profile_id=ANY(v_users))
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE slug='booking-concurrency-v2-fixture')
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE id='92000000-0000-4000-8000-000000000001')
     OR EXISTS (SELECT 1 FROM public.bookings WHERE id IN (
       '94000000-0000-4000-8000-000000000001'::uuid,
       '94000000-0000-4000-8000-000000000002'::uuid,
       '94000000-0000-4000-8000-000000000003'::uuid,
       '94000000-0000-4000-8000-000000000004'::uuid))
     OR EXISTS (SELECT 1 FROM public.addresses WHERE id IN (
       '93000000-0000-4000-8000-000000000001'::uuid,
       '93000000-0000-4000-8000-000000000002'::uuid,
       '93000000-0000-4000-8000-000000000003'::uuid))
     OR EXISTS (SELECT 1 FROM public.technician_service_categories
       WHERE technician_profile_id='91000000-0000-4000-8000-000000000004'
         AND category_id='92000000-0000-4000-8000-000000000001') THEN
    RAISE EXCEPTION 'Concurrency fixture collision; no rows were changed';
  END IF;
  INSERT INTO auth.users (id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data)
  VALUES
    (v_users[1],'authenticated','authenticated','booking-concurrency-v2-cancel@example.invalid','',now(),'{"provider":"email","providers":["email"]}','{"full_name":"Concurrency V2 Cancel","role":"customer","phone":"0800000201"}'),
    (v_users[2],'authenticated','authenticated','booking-concurrency-v2-delete-accept@example.invalid','',now(),'{"provider":"email","providers":["email"]}','{"full_name":"Concurrency V2 Delete Accept","role":"customer","phone":"0800000202"}'),
    (v_users[3],'authenticated','authenticated','booking-concurrency-v2-delete-cancel@example.invalid','',now(),'{"provider":"email","providers":["email"]}','{"full_name":"Concurrency V2 Delete Cancel","role":"customer","phone":"0800000203"}'),
    (v_users[4],'authenticated','authenticated','booking-concurrency-v2-technician@example.invalid','',now(),'{"provider":"email","providers":["email"]}','{"full_name":"Concurrency V2 Technician","role":"technician","phone":"0800000204"}');
  INSERT INTO public.service_categories(id,name,slug,is_active)
  VALUES ('92000000-0000-4000-8000-000000000001','Concurrency Fixture V2','booking-concurrency-v2-fixture',true);
  UPDATE public.technician_profiles SET status='approved',approved_at=now() WHERE profile_id=v_users[4];
  INSERT INTO public.technician_service_categories(technician_profile_id,category_id)
  VALUES(v_users[4],'92000000-0000-4000-8000-000000000001');
  INSERT INTO public.addresses(id,user_id,label,recipient_name,phone,address_line,subdistrict,district,province,postal_code,is_default)
  VALUES
    ('93000000-0000-4000-8000-000000000001',v_users[1],'Fixture','Concurrency V2 Cancel','0800000201','1 Race Road V2','Subdistrict','District','Province','10131',true),
    ('93000000-0000-4000-8000-000000000002',v_users[2],'Fixture','Concurrency V2 Delete Accept','0800000202','2 Race Road V2','Subdistrict','District','Province','10132',true),
    ('93000000-0000-4000-8000-000000000003',v_users[3],'Fixture','Concurrency V2 Delete Cancel','0800000203','3 Race Road V2','Subdistrict','District','Province','10133',true);
  INSERT INTO public.bookings
    (id,customer_profile_id,technician_profile_id,service_category_id,address_id,
     address_label_snapshot,address_recipient_name_snapshot,address_phone_snapshot,
     address_line_snapshot,address_subdistrict_snapshot,address_district_snapshot,
     address_province_snapshot,address_postal_code_snapshot,scheduled_at,problem_description)
  VALUES
    ('94000000-0000-4000-8000-000000000001',v_users[1],v_users[4],'92000000-0000-4000-8000-000000000001','93000000-0000-4000-8000-000000000001','Fixture','Concurrency V2 Cancel','0800000201','1 Race Road V2','Subdistrict','District','Province','10131',now()+interval '2 days','accept/cancel concurrency fixture v2'),
    ('94000000-0000-4000-8000-000000000002',v_users[2],v_users[4],'92000000-0000-4000-8000-000000000001','93000000-0000-4000-8000-000000000002','Fixture','Concurrency V2 Delete Accept','0800000202','2 Race Road V2','Subdistrict','District','Province','10132',now()+interval '3 days','accept/delete concurrency fixture v2'),
    ('94000000-0000-4000-8000-000000000003',v_users[3],v_users[4],'92000000-0000-4000-8000-000000000001','93000000-0000-4000-8000-000000000003','Fixture','Concurrency V2 Delete Cancel','0800000203','3 Race Road V2','Subdistrict','District','Province','10133',now()+interval '4 days','cancel/delete concurrency fixture v2'),
    ('94000000-0000-4000-8000-000000000004',v_users[1],v_users[4],'92000000-0000-4000-8000-000000000001','93000000-0000-4000-8000-000000000001','Fixture','Concurrency V2 Duplicate Accept','0800000201','1 Race Road V2','Subdistrict','District','Province','10131',now()+interval '5 days','duplicate accept concurrency fixture v2');
END;
$setup$;
