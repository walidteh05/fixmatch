-- Session B: run concurrently with duplicate_accept_a in another session.
DO $session$
DECLARE
  v_deadline timestamptz;
  v_session_a_seen boolean := false;
  v_rejected boolean := false;
  v_result jsonb;
BEGIN
  PERFORM pg_catalog.set_config(
    'application_name',
    'fixmatch-duplicate-accept-b-' || pg_catalog.pg_backend_pid()::text,
    false);
  RAISE NOTICE 'Session B PID % waits for Session A to lock the booking',
    pg_catalog.pg_backend_pid();
  v_deadline := pg_catalog.clock_timestamp() + interval '60 seconds';
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT EXISTS (
      SELECT 1 FROM pg_catalog.pg_stat_activity active_a
      WHERE active_a.application_name LIKE 'fixmatch-duplicate-accept-a-%'
        AND active_a.pid <> pg_catalog.pg_backend_pid()
        AND active_a.state = 'active'
    ) INTO v_session_a_seen;
    EXIT WHEN v_session_a_seen OR pg_catalog.clock_timestamp() >= v_deadline;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  IF NOT v_session_a_seen THEN
    RAISE EXCEPTION 'Session A is not active; execute A/B in separate concurrent sessions';
  END IF;

  PERFORM set_config('request.jwt.claim.sub','91000000-0000-4000-8000-000000000004',true);
  BEGIN
    v_result := public.transition_booking(
      '94000000-0000-4000-8000-000000000004','accepted',NULL);
    RAISE EXCEPTION 'Duplicate accept unexpectedly succeeded: %', v_result;
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_rejected := true;
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Duplicate accept did not return SQLSTATE 42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bookings
      WHERE id='94000000-0000-4000-8000-000000000004'
        AND status='accepted' AND accepted_at IS NOT NULL) THEN
    RAISE EXCEPTION 'Duplicate accept changed final booking state';
  END IF;
  RAISE NOTICE 'Duplicate accept rejected with 42501; booking remains accepted';
END;
$session$;
