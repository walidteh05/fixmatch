-- Integration coverage for the migration's historical Auth-user backfill.
-- Run only after preparing users without profiles on a separate pre-target
-- disposable stack and applying 20261209090000 there.
BEGIN;
SELECT plan(17);

SELECT is(
  (SELECT count(*)::integer FROM public.profiles
   WHERE id IN (
     '99800000-0000-4000-8000-000000000001'::uuid,
     '99800000-0000-4000-8000-000000000002'::uuid,
     '99800000-0000-4000-8000-000000000003'::uuid,
     '99800000-0000-4000-8000-000000000004'::uuid
   )),
  4,
  'backfill created one profile for each historical Auth user'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000001'::uuid),
  'customer',
  'ordinary historical user receives least-privilege customer role'
);
SELECT is(
  (SELECT full_name FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000001'::uuid),
  'Historical Customer',
  'full_name metadata maps to profile display name'
);
SELECT is(
  (SELECT phone FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000001'::uuid),
  '0800009801',
  'phone metadata maps to profile phone'
);
SELECT is(
  (SELECT email FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000001'::uuid),
  'historical-customer@example.invalid',
  'Auth email maps to profile email'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000002'::uuid),
  'customer',
  'historical technician metadata does not elevate profile role'
);
SELECT is(
  (SELECT full_name FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000002'::uuid),
  'Historical Technician Metadata',
  'historical technician full_name still maps as display data'
);
SELECT is(
  (SELECT phone FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000002'::uuid),
  '0800009802',
  'historical technician phone still maps as display data'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99800000-0000-4000-8000-000000000002'::uuid),
  0,
  'historical technician metadata creates no technician application'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000003'::uuid),
  'customer',
  'historical admin metadata does not elevate profile role'
);
SELECT is(
  (SELECT count(*)::integer FROM private.admin_users
   WHERE user_id = '99800000-0000-4000-8000-000000000003'::uuid),
  0,
  'historical admin metadata creates no private admin entitlement'
);
SELECT is(
  (SELECT count(*)::integer FROM public.technician_profiles
   WHERE profile_id = '99800000-0000-4000-8000-000000000003'::uuid),
  0,
  'historical admin metadata creates no technician application'
);
SELECT is(
  (SELECT role FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000004'::uuid),
  'customer',
  'incomplete historical metadata receives customer role'
);
SELECT is(
  (SELECT full_name FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000004'::uuid),
  'New User',
  'missing full_name uses migration fallback'
);
SELECT is(
  (SELECT phone FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000004'::uuid),
  NULL::text,
  'missing phone remains null'
);
SELECT is(
  (SELECT email FROM public.profiles
   WHERE id = '99800000-0000-4000-8000-000000000004'::uuid),
  'historical-incomplete@example.invalid',
  'incomplete metadata does not affect Auth email mapping'
);
SELECT is(
  (SELECT count(*)::integer
   FROM auth.users AS auth_user
   LEFT JOIN public.profiles AS profile ON profile.id = auth_user.id
   WHERE profile.id IS NULL),
  0,
  'migration postcondition leaves no Auth user without a profile'
);

SELECT * FROM finish();
ROLLBACK;
