
SELECT
    p.proname AS function_name,
    p.proconfig AS function_config,
    pg_get_functiondef(p.oid) AS function_definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN (
      'get_booking_details',
      'transition_booking'
  )
ORDER BY p.proname;
