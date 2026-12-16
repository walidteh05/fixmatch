-- Session A: run first; start matching Session B while this statement is active.
DO $session$
DECLARE
  v_result jsonb;
  v_deadline timestamp with time zone;
  v_block_seen boolean := false;
BEGIN
  PERFORM set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000003',true);
  v_result := public.transition_booking('94000000-0000-4000-8000-000000000003','cancelled','other');
  IF v_result->>'status' <> 'cancelled' THEN RAISE EXCEPTION 'Session A did not cancel booking'; END IF;
  PERFORM pg_catalog.set_config(
    'application_name',
    'booking-concurrency-v2-cancel-delete-a-ready-' || pg_catalog.pg_backend_pid()::text,
    false
  );
  RAISE NOTICE 'Session A backend PID % holds the cancelled booking lock; start Session B now', pg_catalog.pg_backend_pid();
  v_deadline := pg_catalog.clock_timestamp() + interval '60 seconds';
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_stat_activity waiting
      WHERE waiting.application_name LIKE 'booking-concurrency-v2-cancel-delete-b-%'
        AND waiting.pid <> pg_catalog.pg_backend_pid()
        AND waiting.state = 'active'
        AND waiting.wait_event_type = 'Lock'
        AND pg_catalog.pg_blocking_pids(waiting.pid)
          @> ARRAY[pg_catalog.pg_backend_pid()]
    ) INTO v_block_seen;
    EXIT WHEN v_block_seen OR pg_catalog.clock_timestamp() >= v_deadline;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  IF NOT v_block_seen THEN
    RAISE EXCEPTION 'Session B was not observed blocked by this Session A on the fixture account';
  END IF;
  RAISE NOTICE 'Verified Session B is blocked by Session A PID %', pg_catalog.pg_backend_pid();
END;
$session$;
