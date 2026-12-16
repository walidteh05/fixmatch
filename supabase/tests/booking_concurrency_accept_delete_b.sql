-- Session B: starts while Session A holds participant profile locks.
DO $session$
DECLARE
  v_rows integer;
  v_deadline timestamp with time zone;
  v_session_a_seen boolean := false;
BEGIN
  PERFORM pg_catalog.set_config(
    'application_name',
    'booking-concurrency-v2-accept-delete-b-' || pg_catalog.pg_backend_pid()::text,
    false
  );
  RAISE NOTICE 'Session B backend PID % is waiting for Session A readiness', pg_catalog.pg_backend_pid();
  v_deadline := pg_catalog.clock_timestamp() + interval '60 seconds';
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT EXISTS (
      SELECT 1
      FROM pg_catalog.pg_stat_activity active_a
      WHERE active_a.application_name LIKE 'booking-concurrency-v2-accept-delete-a-ready-%'
        AND active_a.pid <> pg_catalog.pg_backend_pid()
        AND active_a.state = 'active'
    ) INTO v_session_a_seen;
    EXIT WHEN v_session_a_seen OR pg_catalog.clock_timestamp() >= v_deadline;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  IF NOT v_session_a_seen THEN
    RAISE EXCEPTION 'Session A was not observed holding the accepted booking lock before deadline';
  END IF;

  DELETE FROM auth.users
  WHERE id='91000000-0000-4000-8000-000000000002'
    AND email='booking-concurrency-v2-delete-accept@example.invalid';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows <> 1 THEN RAISE EXCEPTION 'Expected to delete exactly the synthetic concurrency account'; END IF;
  IF EXISTS (SELECT 1 FROM auth.users WHERE id='91000000-0000-4000-8000-000000000002') THEN
    RAISE EXCEPTION 'Synthetic customer Auth User still exists after deletion';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles WHERE id='91000000-0000-4000-8000-000000000002') THEN
    RAISE EXCEPTION 'Synthetic customer Profile still exists after deletion';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.bookings WHERE id='94000000-0000-4000-8000-000000000002'
      AND status='cancelled' AND cancellation_reason_code='account_deleted'
      AND customer_profile_id IS NULL
      AND address_id IS NULL
      AND problem_description IS NULL
      AND address_label_snapshot IS NULL
      AND address_recipient_name_snapshot IS NULL
      AND address_phone_snapshot IS NULL
      AND address_line_snapshot IS NULL
      AND address_subdistrict_snapshot IS NULL
      AND address_district_snapshot IS NULL
      AND address_province_snapshot IS NULL
      AND address_postal_code_snapshot IS NULL
      AND address_additional_details_snapshot IS NULL
      AND rejection_reason_detail IS NULL
      AND cancellation_reason_detail IS NULL
      AND accepted_at IS NOT NULL
      AND cancelled_at IS NOT NULL
      AND pii_redacted_at IS NOT NULL) THEN
    RAISE EXCEPTION 'Account deletion did not redact accepted booking after Session A committed';
  END IF;
END;
$session$;
