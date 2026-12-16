-- Session B: wait until A marks that its RPC returned while retaining the
-- transaction lock, then call the competing RPC on a separate backend.
BEGIN;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','99100000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config('application_name',
  'fixmatch-address-default-v2-b-waiting', false);
SELECT pg_catalog.set_config('statement_timeout', '240s', false);
SELECT pg_catalog.pg_backend_pid() AS session_b_pid;

DO $wait_for_a$
DECLARE
  v_deadline timestamptz := pg_catalog.clock_timestamp() + interval '180 seconds';
  v_a_pid integer;
BEGIN
  LOOP
    PERFORM pg_catalog.pg_stat_clear_snapshot();
    SELECT activity.pid INTO v_a_pid
    FROM pg_catalog.pg_stat_activity AS activity
    WHERE activity.application_name = 'fixmatch-address-default-v2-a-locked'
      AND activity.pid <> pg_catalog.pg_backend_pid()
      AND activity.state = 'active'
    LIMIT 1;

    EXIT WHEN v_a_pid IS NOT NULL;
    IF pg_catalog.clock_timestamp() >= v_deadline THEN
      RAISE EXCEPTION 'FAIL: Session A did not reach the locked phase before deadline';
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  RAISE NOTICE 'Session A PID % is holding its open transaction; starting competing RPC', v_a_pid;
END;
$wait_for_a$;

-- This call must wait for A's profile row lock. A independently verifies the
-- backend PID, active state, Lock wait and pg_blocking_pids relationship.
SET LOCAL ROLE authenticated;
SELECT public.set_default_address(
  '99100000-0000-4000-8000-000000000102'::uuid);
RESET ROLE;

DO $assert_final_in_transaction$
BEGIN
  IF (SELECT pg_catalog.count(*) FROM public.addresses
      WHERE user_id = '99100000-0000-4000-8000-000000000001'
        AND is_default) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000102'
         AND user_id = '99100000-0000-4000-8000-000000000001'
         AND is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000101'
         AND user_id = '99100000-0000-4000-8000-000000000001'
         AND NOT is_default)
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99100000-0000-4000-8000-000000000103'
         AND user_id = '99100000-0000-4000-8000-000000000002'
         AND label = 'Outsider Control'
         AND recipient_name = 'Address Default V2 Outsider'
         AND phone = '0800000202'
         AND address_line = '103 Fixture Road'
         AND subdistrict = 'Fixture Subdistrict'
         AND district = 'Fixture District'
         AND province = 'Fixture Province'
         AND postal_code = '10203'
         AND is_default) THEN
    RAISE EXCEPTION 'FAIL: Session B did not become the sole final default';
  END IF;
END;
$assert_final_in_transaction$;

COMMIT;
SELECT 'SESSION_B_COMMITTED' AS result, pg_catalog.pg_backend_pid() AS session_b_pid;
