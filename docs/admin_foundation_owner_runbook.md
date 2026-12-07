# Admin Foundation Owner Runbook

This runbook applies to the private Admin grant table introduced by
`20261207150930_admin_foundation.sql`. It is for the Project Owner operating the
database as the trusted `postgres` database role. It is not an application API.

Admin identities are stored in `private.admin_users`. The application does not
register Admins, and neither `profiles.role` nor Auth user metadata grants Admin
access. The database authorization helper reads the current `auth.uid()` and
checks for an unrevoked grant on every call. Revocation therefore affects the
next database authorization check without waiting for a JWT to expire.

Do not put a database password or Supabase service-role key in Flutter. Do not
grant clients `USAGE` on `private`, direct table privileges, or execute access
to `private.is_admin()`.

## Identify the intended Auth user

Use an owner-controlled SQL session and search by the exact email supplied and
verified out of band by the Project Owner:

```sql
SELECT id, email, created_at
FROM auth.users
WHERE pg_catalog.lower(email) = pg_catalog.lower('verified-user@example.com');
```

Confirm that exactly one row is returned and independently verify the UUID and
identity with the intended person before provisioning. Stop if no row or more
than one row is returned. The email is only a lookup aid; the UUID is the
identity key used below. Do not trust a UUID or email supplied only by a client.

## Provision

After verifying the UUID, insert an active grant in an owner-controlled session:

```sql
INSERT INTO private.admin_users (user_id)
VALUES ('00000000-0000-4000-8000-000000000000'::uuid);
```

The unique partial index rejects a second active grant for the same Auth user.
Do not seed real Admin identities in migrations or test fixtures outside a
rolled-back test transaction.

Verify the grant as the Project Owner:

```sql
SELECT user_id, granted_at, revoked_at, revocation_reason
FROM private.admin_users
WHERE user_id = '00000000-0000-4000-8000-000000000000'::uuid
ORDER BY granted_at DESC;
```

An active grant has `revoked_at IS NULL`. Keep the verification output within
the owner-controlled session and avoid sharing it unnecessarily.

## Revoke

Revoke access by updating the active grant. Provide a brief non-empty reason
where possible:

```sql
UPDATE private.admin_users
SET revoked_at = pg_catalog.clock_timestamp(),
    revocation_reason = 'Owner-approved access revocation'
WHERE user_id = '00000000-0000-4000-8000-000000000000'::uuid
  AND revoked_at IS NULL;
```

Confirm exactly one row was updated, then verify that no active grant remains:

```sql
SELECT EXISTS (
  SELECT 1
  FROM private.admin_users
  WHERE user_id = '00000000-0000-4000-8000-000000000000'::uuid
    AND revoked_at IS NULL
) AS is_active_admin;
```

The result must be `false`. Revoked grant rows are retained for owner review;
Auth user deletion cascades to grant rows so it does not block account deletion.
Admin audit rows intentionally have no Auth-user or Booking foreign key, so
future audit history is retained if those records are later deleted.

## Operational boundary

This phase does not create Admin Booking Management RPCs or a Flutter Admin UI.
Future privileged RPCs should be owned by `postgres`, use
`SECURITY DEFINER SET search_path = ''`, fully qualify objects, and call
`private.is_admin()` before reading or changing privileged data. They should
write `private.admin_audit_logs` in the same transaction as each administrative
action. Do not use direct client table access as a substitute.
