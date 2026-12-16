-- Session B: run in a separate terminal while Session A is active.
DO $session$
DECLARE
  v_result jsonb;
  v_deadline timestamp with time zone;
  v_session_a_seen boolean := false;
BEGIN
  PERFORM pg_catalog.set_config(
    'application_name',
    'fixmatch-ac-94000000-0000-4000-8000-000000000001-b-' || pg_catalog.pg_backend_pid()::text,
    false
  );
  RAISE NOTICE 'Session B backend PID % is ready; waiting for Session A to hold the accepted booking lock',
    pg_catalog.pg_backend_pid();
  v_deadline := pg_catalog.clock_timestamp() + interval '60 seconds';
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_stat_activity active_a
      WHERE active_a.application_name LIKE 'fixmatch-ac-94000000-0000-4000-8000-000000000001-a-ready-%'
        AND active_a.pid <> pg_catalog.pg_backend_pid()
        AND active_a.state = 'active'
    ) INTO v_session_a_seen;
    EXIT WHEN v_session_a_seen OR pg_catalog.clock_timestamp() >= v_deadline;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  IF NOT v_session_a_seen THEN
    RAISE EXCEPTION 'Session A is not active; start Session A and B as separate concurrent CLI invocations';
  END IF;
  PERFORM set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000001',true);
  v_result := public.transition_booking('94000000-0000-4000-8000-000000000001','cancelled','other');
  IF v_result->>'status' <> 'cancelled' THEN RAISE EXCEPTION 'Session B did not cancel after accept committed'; END IF;
END;
$session$;
