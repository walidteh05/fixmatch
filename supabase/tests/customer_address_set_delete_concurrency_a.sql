-- Session A holds the customer profile lock after setting address 201.
-- Session B's delete of owned address 202 must wait on this exact backend.
BEGIN;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','99200000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config(
  'application_name','fixmatch-address-set-delete-v1-a-starting',false);
SELECT pg_catalog.set_config('statement_timeout','240s',false);
SELECT pg_catalog.pg_backend_pid() AS session_a_pid;

SET LOCAL ROLE authenticated;
SELECT public.set_default_address(
  '99200000-0000-4000-8000-000000000201'::uuid);
RESET ROLE;

SELECT pg_catalog.set_config(
  'application_name','fixmatch-address-set-delete-v1-a-locked',false);

DO $assert_block$
DECLARE
  v_deadline timestamptz := pg_catalog.clock_timestamp() + interval '180 seconds';
  v_a_pid integer := pg_catalog.pg_backend_pid();
  v_b_pid integer;
BEGIN
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT activity.pid INTO v_b_pid
    FROM pg_catalog.pg_stat_activity AS activity
    WHERE activity.application_name = 'fixmatch-address-set-delete-v1-b-waiting'
      AND activity.pid <> v_a_pid
      AND activity.state = 'active'
      AND activity.wait_event_type = 'Lock'
      AND v_a_pid = ANY(pg_catalog.pg_blocking_pids(activity.pid))
    LIMIT 1;

    EXIT WHEN v_b_pid IS NOT NULL;
    IF pg_catalog.clock_timestamp() >= v_deadline THEN
      RAISE EXCEPTION
        'FAIL: Session B delete was not blocked by Session A PID %', v_a_pid;
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;

  RAISE NOTICE
    'PASS: Session B PID % is active, waiting on Lock, blocked by Session A PID %',
    v_b_pid, v_a_pid;
END;
$assert_block$;

COMMIT;
SELECT 'SESSION_A_COMMITTED' AS result, pg_catalog.pg_backend_pid() AS session_a_pid;
