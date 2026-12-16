-- Session A: run first, then start duplicate_accept_b in a separate session.
DO $session$
DECLARE
  v_result jsonb;
  v_deadline timestamptz;
  v_blocked_pid integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000004',true);
  v_result := public.transition_booking(
    '94000000-0000-4000-8000-000000000004','accepted',NULL);
  IF v_result->>'status' <> 'accepted' THEN
    RAISE EXCEPTION 'Session A did not accept the fixture booking';
  END IF;
  PERFORM pg_catalog.set_config(
    'application_name',
    'fixmatch-duplicate-accept-a-' || pg_catalog.pg_backend_pid()::text,
    false);
  RAISE NOTICE 'Session A PID % holds the accepted booking; start Session B',
    pg_catalog.pg_backend_pid();
  v_deadline := pg_catalog.clock_timestamp() + interval '60 seconds';
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT waiting.pid INTO v_blocked_pid
    FROM pg_catalog.pg_stat_activity waiting
    WHERE waiting.application_name LIKE 'fixmatch-duplicate-accept-b-%'
      AND waiting.pid <> pg_catalog.pg_backend_pid()
      AND waiting.state = 'active'
      AND waiting.wait_event_type = 'Lock'
      AND pg_catalog.pg_blocking_pids(waiting.pid)
        @> ARRAY[pg_catalog.pg_backend_pid()]
    LIMIT 1;
    EXIT WHEN v_blocked_pid IS NOT NULL
      OR pg_catalog.clock_timestamp() >= v_deadline;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  IF v_blocked_pid IS NULL THEN
    RAISE EXCEPTION 'Duplicate accept Session B was not blocked by Session A';
  END IF;
  RAISE NOTICE 'Verified Session B PID % waits on Session A PID %',
    v_blocked_pid, pg_catalog.pg_backend_pid();
END;
$session$;
