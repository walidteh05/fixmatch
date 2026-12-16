-- Session A: acquire the customer's profile lock via set_default_address,
-- retain it in this transaction, prove B is blocked by this exact backend,
-- then commit to release B. Execute in its own persistent CLI connection.
BEGIN;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','99100000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-default-v2-a-starting', false);
SELECT pg_catalog.set_config('statement_timeout', '240s', false);
SELECT pg_catalog.pg_backend_pid() AS session_a_pid;

SET LOCAL ROLE authenticated;
SELECT public.set_default_address(
  '99100000-0000-4000-8000-000000000101'::uuid);
RESET ROLE;

-- Changing the label only after the RPC returns proves its profile FOR UPDATE
-- lock has been acquired while this transaction remains open.
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-default-v2-a-locked', false);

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
    WHERE activity.application_name = 'fixmatch-address-default-v2-b-waiting'
      AND activity.pid <> v_a_pid
      AND activity.state = 'active'
      AND activity.wait_event_type = 'Lock'
      AND v_a_pid = ANY(pg_catalog.pg_blocking_pids(activity.pid))
    LIMIT 1;

    EXIT WHEN v_b_pid IS NOT NULL;
    IF pg_catalog.clock_timestamp() >= v_deadline THEN
      RAISE EXCEPTION
        'FAIL: no Session B Lock wait blocked by Session A PID % was observed', v_a_pid;
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;

  RAISE NOTICE 'PASS: Session B PID % is active, waiting on Lock, blocked by Session A PID %',
    v_b_pid, v_a_pid;
END;
$assert_block$;

COMMIT;
SELECT 'SESSION_A_COMMITTED' AS result, pg_catalog.pg_backend_pid() AS session_a_pid;
