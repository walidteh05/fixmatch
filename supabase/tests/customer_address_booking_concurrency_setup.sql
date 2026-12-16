-- One-time Phase 2 Local concurrency fixture setup. Do not run remotely.
BEGIN;
DO $preflight$
BEGIN
  IF EXISTS (SELECT 1 FROM auth.users WHERE id IN (
       '99510000-0000-4000-8000-000000000001'::uuid,
       '99510000-0000-4000-8000-000000000002'::uuid))
     OR EXISTS (SELECT 1 FROM auth.users WHERE email LIKE 'address-booking-v1-%@example.invalid')
     OR EXISTS (SELECT 1 FROM public.service_categories WHERE
       id='99520000-0000-4000-8000-000000000001'::uuid
       OR slug='address-booking-v1-fixture'
       OR name='Address Booking Concurrency Fixture')
     OR EXISTS (SELECT 1 FROM public.addresses WHERE
       id='99530000-0000-4000-8000-000000000001'::uuid)
     OR EXISTS (SELECT 1 FROM public.bookings WHERE
       problem_description LIKE 'phase2-concurrency-%'
       AND customer_profile_id='99510000-0000-4000-8000-000000000001'::uuid) THEN
    RAISE EXCEPTION 'Phase 2 concurrency fixture collision; no rows were changed';
  END IF;
END;
$preflight$;

INSERT INTO auth.users (id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES
  ('99510000-0000-4000-8000-000000000001','authenticated','authenticated',
   'address-booking-v1-customer@example.invalid','',pg_catalog.now(),
   '{"provider":"email","providers":["email"]}',
   '{"full_name":"Concurrency Customer","role":"customer","phone":"0800000501"}'),
  ('99510000-0000-4000-8000-000000000002','authenticated','authenticated',
   'address-booking-v1-technician@example.invalid','',pg_catalog.now(),
   '{"provider":"email","providers":["email"]}',
   '{"full_name":"Concurrency Technician","role":"technician","phone":"0800000502"}');

INSERT INTO public.service_categories (id, name, slug, is_active)
VALUES ('99520000-0000-4000-8000-000000000001',
        'Address Booking Concurrency Fixture','address-booking-v1-fixture',true);
UPDATE public.technician_profiles
SET status='approved', approved_at=pg_catalog.now()
WHERE profile_id='99510000-0000-4000-8000-000000000002';
INSERT INTO public.technician_service_categories (technician_profile_id,category_id)
VALUES ('99510000-0000-4000-8000-000000000002',
        '99520000-0000-4000-8000-000000000001');
INSERT INTO public.addresses
  (id,user_id,label,recipient_name,phone,address_line,subdistrict,district,
   province,postal_code,is_default,latitude,longitude)
VALUES
  ('99530000-0000-4000-8000-000000000001',
   '99510000-0000-4000-8000-000000000001','Concurrency Home',
   'Concurrency Customer','0800000501','1 Concurrency Road',
   'Fixture Subdistrict','Fixture District','Fixture Province','10501',
   true,13.7563,100.5018);
COMMIT;
