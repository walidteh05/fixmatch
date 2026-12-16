-- Session B performs the competing owned-address delete in a separate backend,
-- then verifies cross-user delete isolation and the final invariant.
BEGIN;
SELECT pg_catalog.set_config(
  'request.jwt.claim.sub','99200000-0000-4000-8000-000000000001',true);
SELECT pg_catalog.set_config(
  'application_name','fixmatch-address-set-delete-v1-b-waiting',false);
SELECT pg_catalog.set_config('statement_timeout','240s',false);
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
    WHERE activity.application_name = 'fixmatch-address-set-delete-v1-a-locked'
      AND activity.pid <> pg_catalog.pg_backend_pid()
      AND activity.state = 'active'
    LIMIT 1;

    EXIT WHEN v_a_pid IS NOT NULL;
    IF pg_catalog.clock_timestamp() >= v_deadline THEN
      RAISE EXCEPTION 'FAIL: Session A did not reach the locked phase';
    END IF;
    PERFORM pg_catalog.pg_sleep(0.1);
  END LOOP;
  RAISE NOTICE 'Session A PID % holds its open transaction; invoking delete', v_a_pid;
END;
$wait_for_a$;

SET LOCAL ROLE authenticated;
SELECT public.delete_customer_address(
  '99200000-0000-4000-8000-000000000202'::uuid);
RESET ROLE;

DO $assert_final_in_transaction$
BEGIN
  IF (SELECT pg_catalog.count(*) FROM public.addresses
      WHERE user_id = '99200000-0000-4000-8000-000000000001'
        AND is_default) <> 1
     OR NOT EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000201'
         AND user_id = '99200000-0000-4000-8000-000000000001'
         AND is_default)
     OR EXISTS (SELECT 1 FROM public.addresses
       WHERE id = '99200000-0000-4000-8000-000000000202') THEN
    RAISE EXCEPTION 'FAIL: concurrent set/delete left an invalid customer address state';
  END IF;
END;
$assert_final_in_transaction$;

-- The authenticated customer must not delete the outsider's control address.
SET LOCAL ROLE authenticated;
DO $assert_ownership$
BEGIN
  BEGIN
    PERFORM public.delete_customer_address(
      '99200000-0000-4000-8000-000000000203'::uuid);
    RAISE EXCEPTION 'FAIL: customer deleted another user address';
  EXCEPTION WHEN SQLSTATE '42501' THEN
    RAISE NOTICE 'PASS: customer cannot delete another user address';
  END;
END;
$assert_ownership$;
RESET ROLE;

DO $assert_outsider_unchanged$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.addresses
      WHERE id = '99200000-0000-4000-8000-000000000203'
        AND user_id = '99200000-0000-4000-8000-000000000002'
        AND label = 'Outsider control'
        AND recipient_name = 'Set Delete V1 Outsider'
        AND phone = '0800000302'
        AND address_line = '203 Fixture Road'
        AND subdistrict = 'Fixture Subdistrict'
        AND district = 'Fixture District'
        AND province = 'Fixture Province'
        AND postal_code = '10303'
        AND is_default) THEN
    RAISE EXCEPTION 'FAIL: outsider control address changed or was deleted';
  END IF;
END;
$assert_outsider_unchanged$;

COMMIT;
SELECT 'SESSION_B_COMMITTED' AS result, pg_catalog.pg_backend_pid() AS session_b_pid;
