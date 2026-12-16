-- Session B: create waits for an address update; then update waits for booking.
-- Run in its own backend concurrently with customer_address_booking_concurrency_a.sql.
SELECT pg_catalog.set_config('statement_timeout','240s',false);
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-booking-v1-b-create-waiting',false);
DO $wait_for_update$
DECLARE
  v_deadline timestamptz := pg_catalog.clock_timestamp()+interval '180 seconds';
BEGIN
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    EXIT WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_stat_activity a
      WHERE a.application_name='fixmatch-address-booking-v1-a-update-locked'
        AND a.state='active');
    IF pg_catalog.clock_timestamp()>=v_deadline THEN
      RAISE EXCEPTION 'FAIL: update session did not acquire its address transaction first';
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
END;
$wait_for_update$;

BEGIN;
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99510000-0000-4000-8000-000000000001',true);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('fixmatch.phase2.booking_b',
  public.create_booking(
    '99510000-0000-4000-8000-000000000002'::uuid,
    '99520000-0000-4000-8000-000000000001'::uuid,
    '99530000-0000-4000-8000-000000000001'::uuid,
    pg_catalog.now()+interval '1 day','phase2-concurrency-b-booking')::text,false);
RESET ROLE;
DO $assert_updated_snapshot$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.bookings
      WHERE id=pg_catalog.current_setting('fixmatch.phase2.booking_b')::uuid
        AND address_latitude_snapshot=14.25
        AND address_longitude_snapshot=101.25) THEN
    RAISE EXCEPTION 'FAIL: booking did not see the committed address coordinates';
  END IF;
END;
$assert_updated_snapshot$;
COMMIT;
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-booking-v1-b-booking-committed',false);

SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-booking-v1-b-update-waiting',false);
DO $wait_for_booking$
DECLARE
  v_deadline timestamptz := pg_catalog.clock_timestamp()+interval '180 seconds';
BEGIN
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    EXIT WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_stat_activity a
      WHERE a.application_name='fixmatch-address-booking-v1-a-booking-locked'
        AND a.state='active');
    IF pg_catalog.clock_timestamp()>=v_deadline THEN
      RAISE EXCEPTION 'FAIL: booking session did not acquire its transaction first';
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
END;
$wait_for_booking$;

BEGIN;
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99510000-0000-4000-8000-000000000001',true);
SET LOCAL ROLE authenticated;
SELECT public.update_customer_address(
  '99530000-0000-4000-8000-000000000001'::uuid,
  'Concurrency Final','Concurrency Customer','0800000501',
  '1 Final Concurrency Road','Fixture Subdistrict','Fixture District',
  'Fixture Province','10501',NULL,15.5,102.5);
RESET ROLE;

DO $assert_both_snapshots_immutable$
BEGIN
  IF (SELECT pg_catalog.count(*) FROM public.bookings
      WHERE customer_profile_id='99510000-0000-4000-8000-000000000001'
        AND problem_description LIKE 'phase2-concurrency-%'
        AND address_latitude_snapshot=14.25
        AND address_longitude_snapshot=101.25) <> 2
     OR EXISTS (SELECT 1 FROM public.bookings
       WHERE customer_profile_id='99510000-0000-4000-8000-000000000001'
         AND problem_description LIKE 'phase2-concurrency-%'
         AND (address_latitude_snapshot<>14.25
           OR address_longitude_snapshot<>101.25)) THEN
    RAISE EXCEPTION 'FAIL: address update changed a booking location snapshot';
  END IF;
END;
$assert_both_snapshots_immutable$;
COMMIT;
SELECT 'SESSION_B_PHASES_COMMITTED' AS result;
