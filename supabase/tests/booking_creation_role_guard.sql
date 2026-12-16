-- Synthetic, read-only cases for the Booking creation Preflight role guard.
-- This constant-only SELECT creates no roles/database objects and reads no
-- project data. The classification below mirrors the Draft predicate.
WITH cases (
  case_name, role_name,
  rolinherit, rolsuper, rolcreaterole, rolcreatedb, rolcanlogin,
  rolbypassrls, rolreplication, rolconnlimit, rolconfig_is_null,
  rolvaliduntil,
  direct_membership_count, direct_postgres_membership_count,
  grantor_is_supabase_admin, inherit_option, set_option, admin_option,
  member_of_api_role, member_of_postgres, expected_blocked
) AS (
  VALUES
    (
      'managed role exact expected shape', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, false
    ),
    (
      'managed role accepts non-NULL expiry even when already expired', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      statement_timestamp() - INTERVAL '1 day',
      1, 1, true, false, true, false, true, true, false
    ),
    (
      'same name with role INHERIT enabled', 'cli_login_postgres',
      true, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with SUPERUSER enabled', 'cli_login_postgres',
      false, true, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with CREATEROLE enabled', 'cli_login_postgres',
      false, false, true, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with CREATEDB enabled', 'cli_login_postgres',
      false, false, false, true, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with LOGIN disabled', 'cli_login_postgres',
      false, false, false, false, false, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with BYPASSRLS enabled', 'cli_login_postgres',
      false, false, false, false, true, true, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with REPLICATION enabled', 'cli_login_postgres',
      false, false, false, false, true, false, true, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with connection limit other than -1', 'cli_login_postgres',
      false, false, false, false, true, false, false, 5, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with role configuration set', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, false,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with wrong grantor', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, false, false, true, false, true, true, true
    ),
    (
      'same name with membership INHERIT enabled', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, true, true, false, true, true, true
    ),
    (
      'same name without expected SET option', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, false, false, true, true, true
    ),
    (
      'same name with ADMIN option', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, true, false, true, true, true, true, true
    ),
    (
      'same name with an extra direct membership', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      2, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with NULL expiry', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      NULL::timestamptz,
      1, 1, true, false, true, false, true, true, true
    ),
    (
      'same name with no direct postgres membership', 'cli_login_postgres',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 0, true, false, true, false, true, true, true
    ),
    (
      'custom role with inherited API membership', 'custom_api_reader',
      true, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 0, false, true, true, false, true, false, true
    ),
    (
      'custom role with SET path to postgres/owner', 'custom_owner_bridge',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 1, false, false, true, false, false, true, true
    ),
    (
      'custom SUPERUSER is skipped by the existing generic predicate', 'custom_superuser',
      false, true, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      1, 0, false, false, true, false, true, false, false
    ),
    (
      'postgres allowlist entry is skipped', 'postgres',
      false, true, true, true, true, true, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, true, true, false
    ),
    (
      'anon allowlist entry is skipped', 'anon',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, true, false, false
    ),
    (
      'authenticated allowlist entry is skipped', 'authenticated',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, true, false, false
    ),
    (
      'service_role allowlist entry is skipped', 'service_role',
      false, false, false, false, true, true, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, true, false, false
    ),
    (
      'authenticator allowlist entry is skipped', 'authenticator',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, true, false, false
    ),
    (
      'supabase_storage_admin allowlist entry is skipped', 'supabase_storage_admin',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, true, false, false
    ),
    (
      'supabase_realtime_admin allowlist entry is skipped', 'supabase_realtime_admin',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, true, false, false
    ),
    (
      'unrelated custom role with no protected membership', 'custom_unrelated',
      false, false, false, false, true, false, false, -1, true,
      TIMESTAMPTZ '2027-01-01 00:00:00+00',
      0, 0, false, false, false, false, false, false, false
    )
), classified AS (
  SELECT c.*,
         (
           c.role_name = 'cli_login_postgres'
           AND c.rolinherit IS FALSE
           AND c.rolsuper IS FALSE
           AND c.rolcreaterole IS FALSE
           AND c.rolcreatedb IS FALSE
           AND c.rolcanlogin IS TRUE
           AND c.rolbypassrls IS FALSE
           AND c.rolreplication IS FALSE
           AND c.rolconnlimit = -1
           AND c.rolconfig_is_null IS TRUE
           AND c.rolvaliduntil IS NOT NULL
           AND c.direct_membership_count = 1
           AND c.direct_postgres_membership_count = 1
           AND c.grantor_is_supabase_admin IS TRUE
           AND c.inherit_option IS FALSE
           AND c.set_option IS TRUE
           AND c.admin_option IS FALSE
         ) AS managed_cli_role_matches
  FROM cases c
), evaluated AS (
  SELECT c.*,
         (
           (c.role_name = 'cli_login_postgres'
            AND NOT c.managed_cli_role_matches)
           OR (
             NOT c.rolsuper
             AND c.role_name NOT IN (
               'postgres', 'anon', 'authenticated', 'service_role',
               'authenticator', 'supabase_storage_admin',
               'supabase_realtime_admin'
             )
             AND NOT c.managed_cli_role_matches
             AND (c.member_of_api_role OR c.member_of_postgres)
           )
         ) AS actual_blocked
  FROM classified c
)
SELECT case_name,
       expected_blocked,
       actual_blocked,
       expected_blocked = actual_blocked AS passed
FROM evaluated
ORDER BY case_name;
