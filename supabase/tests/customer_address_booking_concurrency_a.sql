-- Session A: update wins first, then booking wins first. Run in its own backend.
BEGIN;
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99510000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config('statement_timeout','240s',false);
SET LOCAL ROLE authenticated;
SELECT public.update_customer_address(
  '99530000-0000-4000-8000-000000000001'::uuid,
  'Concurrency Updated','Concurrency Customer','0800000501',
  '1 Updated Concurrency Road','Fixture Subdistrict','Fixture District',
  'Fixture Province','10501',NULL,14.25,101.25);
RESET ROLE;
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-booking-v1-a-update-locked',false);

DO $observe_booking_wait$
DECLARE
  v_deadline timestamptz := pg_catalog.clock_timestamp()+interval '180 seconds';
  v_pid integer;
  v_self integer := pg_catalog.pg_backend_pid();
BEGIN
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT a.pid INTO v_pid FROM pg_catalog.pg_stat_activity a
    WHERE a.application_name='fixmatch-address-booking-v1-b-create-waiting'
      AND a.pid<>v_self AND a.state='active' AND a.wait_event_type='Lock'
      AND v_self=ANY(pg_catalog.pg_blocking_pids(a.pid)) LIMIT 1;
    EXIT WHEN v_pid IS NOT NULL;
    IF pg_catalog.clock_timestamp()>=v_deadline THEN
      RAISE EXCEPTION 'FAIL: booking session was not observed blocked by update session';
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  RAISE NOTICE 'PASS: booking backend % waits on update backend %',v_pid,v_self;
END;
$observe_booking_wait$;
COMMIT;
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-booking-v1-a-update-committed',false);

DO $wait_for_booking_one$
DECLARE
  v_deadline timestamptz := pg_catalog.clock_timestamp()+interval '180 seconds';
BEGIN
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    EXIT WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_stat_activity a
      WHERE a.application_name='fixmatch-address-booking-v1-b-update-waiting'
        AND a.state='active');
    IF pg_catalog.clock_timestamp()>=v_deadline THEN
      RAISE EXCEPTION 'FAIL: first booking session did not finish';
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
END;
$wait_for_booking_one$;

BEGIN;
SELECT pg_catalog.set_config('request.jwt.claim.sub',
  '99510000-0000-4000-8000-000000000001',true);
SET LOCAL ROLE authenticated;
SELECT pg_catalog.set_config('fixmatch.phase2.booking_a',
  public.create_booking(
    '99510000-0000-4000-8000-000000000002'::uuid,
    '99520000-0000-4000-8000-000000000001'::uuid,
    '99530000-0000-4000-8000-000000000001'::uuid,
    pg_catalog.now()+interval '2 days','phase2-concurrency-a-booking')::text,false);
RESET ROLE;
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-booking-v1-a-booking-locked',false);

DO $observe_update_wait$
DECLARE
  v_deadline timestamptz := pg_catalog.clock_timestamp()+interval '180 seconds';
  v_pid integer;
  v_self integer := pg_catalog.pg_backend_pid();
BEGIN
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT a.pid INTO v_pid FROM pg_catalog.pg_stat_activity a
    WHERE a.application_name='fixmatch-address-booking-v1-b-update-waiting'
      AND a.pid<>v_self AND a.state='active' AND a.wait_event_type='Lock'
      AND v_self=ANY(pg_catalog.pg_blocking_pids(a.pid)) LIMIT 1;
    EXIT WHEN v_pid IS NOT NULL;
    IF pg_catalog.clock_timestamp()>=v_deadline THEN
      RAISE EXCEPTION 'FAIL: update session was not observed blocked by booking session';
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  RAISE NOTICE 'PASS: update backend % waits on booking backend %',v_pid,v_self;
END;
$observe_update_wait$;

DO $assert_snapshot_before_release$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.bookings
      WHERE id=pg_catalog.current_setting('fixmatch.phase2.booking_a')::uuid
        AND address_latitude_snapshot=14.25
        AND address_longitude_snapshot=101.25) THEN
    RAISE EXCEPTION 'FAIL: booking did not snapshot address coordinates before update';
  END IF;
END;
$assert_snapshot_before_release$;
COMMIT;
SELECT 'SESSION_A_PHASES_COMMITTED' AS result;
