# Booking Runtime Validation Plan

## Scope and evidence status

This document describes how to validate the Booking database tests on an
approved, isolated Disposable Supabase stack. It does not authorize starting a
stack, applying migrations, running tests, or cleaning fixtures.

Static inspection confirms the test and runner structure described below.
Static review is not runtime evidence. No SQL or concurrency tests were run as
part of this document update. Historical results recorded in earlier project
reports are not evidence that the current Disposable database is ready or that
the current four-race suite passed.

Current evidence labels:

- `booking_runtime_validation.sql`: `plan(3)`; earlier runtime result 3/3 was
  project-owner-reported and is historical.
- `booking_technician_status_authorization.sql`: `plan(32)` and 32 top-level
  pgTAP assertions; current runtime result is **NOT VERIFIED**.
- `customer_booking_history_rpc.sql`: `plan(18)`; earlier 18/18 result was
  reported by the project owner; current runtime result is **NOT VERIFIED**.
- Booking concurrency: four A/B race pairs are present in SQL and the runner;
  current runtime results for all four are **NOT VERIFIED**.

## Migration prerequisites

The Booking foundation files remain Drafts. Apply them only to an explicitly
approved Disposable database after reviewing their Draft/approval requirements.
Never interpret this test plan as approval to apply them to a shared, Main Local,
or Remote database.

The relevant ordered migration files are:

1. `20261206030000_base_booking_prerequisites.sql` — Base tables and Auth
   prerequisites. Draft.
2. `20261206040000_booking_schema.sql` — Booking tables, RPCs, RLS, grants and
   account-delete trigger. Draft.
3. `20261206050000_customer_address_rpcs.sql` and
   `20261206060000_customer_address_customer_role.sql` — Customer Address RPC
   changes, when the selected test/app flow requires them.
4. `20261206220229_customer_booking_history_rpc.sql` — required by the Customer
   Booking History RPC test.
5. `20261207024958_technician_service_categories_read_rpc.sql` — used by the
   Flutter customer booking flow to load technician categories.
6. `20261207150930_admin_foundation.sql` — separate Admin foundation; not a
   direct prerequisite of the Booking tests listed here.
7. `20261208120000_booking_technician_status_authorization.sql` — required by
   Technician Status Authorization behavior.
8. `20261208130000_customer_address_location_foundation.sql` — required by the
   current Technician Status Authorization fixture and the concurrency runner;
   the fixture uses address and booking coordinate columns added here.

Keep the repository migration order intact. In particular, do not apply 0812
or 0813 out of sequence. The concurrency runner checks that migration versions
`20261206030000`, `20261206040000`, `20261208120000`, and `20261208130000` are
present in both local and database migration history. That check is not a
replacement for reviewing the full migration history and resolving any
missing earlier versions.

`20261208140000_customer_address_rpcs_coordinates.sql` and
`20261209090000_existing_auth_user_profile_backfill.sql` are later, separate
scopes. They are not listed as direct prerequisites by the Booking concurrency
runner. Do not apply them solely to run the tests in this plan.

## pgTAP tests

These are separate pgTAP invocations against an already prepared Disposable
stack. The tests do not serve as migration commands. Verify the stack identity,
project root, endpoint, container, volume and PostgreSQL system identifier
before each test phase. Confirm the required migrations are already applied.
Do not use `--remote`, a database URL, or a workdir/config that points to Main
Local or a hosted project. Do not use `db reset` or `db push` as test setup.

The installed CLI help documents `supabase test db [flags] [<path...>]`,
defaults to Local, and supports `--stack`. Use the explicit isolated stack
selector and one test file per invocation:

```powershell
$Repo = 'C:\Users\walid\Documents\Project-FixMatch'
$Workdir = '<approved Disposable project root>'
$Stack = '<exact approved Disposable stack name>'
$SupabaseHome = '<dedicated Disposable SUPABASE_HOME>'

$env:SUPABASE_HOME = $SupabaseHome
$env:SUPABASE_EXPERIMENTAL_STACK = '1'
$env:SUPABASE_TELEMETRY_DISABLED = '1'
$env:DO_NOT_TRACK = '1'

supabase.cmd test db --workdir $Workdir --stack $Stack `
  'supabase/tests/booking_runtime_validation.sql'

supabase.cmd test db --workdir $Workdir --stack $Stack `
  'supabase/tests/booking_technician_status_authorization.sql'

supabase.cmd test db --workdir $Workdir --stack $Stack `
  'supabase/tests/customer_booking_history_rpc.sql'
```

Prerequisites for the individual files:

| Test file | Assertions | Required database state |
|---|---:|---|
| `supabase/tests/booking_runtime_validation.sql` | 3 grouped pgTAP assertions | Base/Booking schema plus 0812 and 0813. Its fixture inserts address latitude/longitude, and it validates the current status-transition RPC. |
| `supabase/tests/booking_technician_status_authorization.sql` | 32 pgTAP assertions | Base/Booking schema plus 0812 and 0813. Current fixture inserts address coordinates and clears coordinate snapshots during test setup. |
| `supabase/tests/customer_booking_history_rpc.sql` | 18 pgTAP assertions | Booking schema and `20261206220229_customer_booking_history_rpc.sql`. |

Capture the complete TAP output and process exit code for each invocation. A
static `plan(N)` count is not a passing test result.

## Four-race concurrency suite

The suite uses `booking_concurrency_setup.sql` once, runs two separate
PostgreSQL sessions for each race, checks final state, verifies that no race
session remains, then invokes guarded cleanup and checks fixture counts. Do not
run setup or cleanup separately from an explicitly reviewed execution plan.

| Race | Session A | Session B | Expected outcome |
|---|---|---|---|
| Accept vs Cancel | Technician accepts and holds the transaction | Customer attempts cancellation | B is observed waiting on A's lock; after A commits, B cancels. Final booking is cancelled with both accepted/cancelled timestamps. |
| Accept vs Account Delete | Technician accepts and holds the transaction | Customer account is deleted | B is observed waiting on A; after A commits, deletion redacts the booking and sets `account_deleted`. |
| Cancel vs Account Delete | Customer cancels and holds the transaction | The same customer account is deleted | B is observed waiting on A; after A commits, deletion redacts the booking, which retains the cancellation outcome expected by the test. |
| Duplicate Accept | Technician accepts and holds the transaction | The same technician attempts to accept again | B is observed waiting on A; after A commits, duplicate transition returns SQLSTATE `42501`; final booking remains accepted. |

Exact files:

- Setup: `supabase/tests/booking_concurrency_setup.sql`
- Accept/Cancel: `supabase/tests/booking_concurrency_accept_cancel_a.sql` and
  `supabase/tests/booking_concurrency_accept_cancel_b.sql`
- Accept/Delete: `supabase/tests/booking_concurrency_accept_delete_a.sql` and
  `supabase/tests/booking_concurrency_accept_delete_b.sql`
- Cancel/Delete: `supabase/tests/booking_concurrency_cancel_delete_a.sql` and
  `supabase/tests/booking_concurrency_cancel_delete_b.sql`
- Duplicate Accept: `supabase/tests/booking_concurrency_duplicate_accept_a.sql`
  and `supabase/tests/booking_concurrency_duplicate_accept_b.sql`
- Cleanup: `supabase/tests/booking_concurrency_cleanup.sql`
- Runner: `scripts/test_booking_concurrency.ps1`

The A scripts require evidence of the corresponding B backend in
`pg_stat_activity`, `wait_event_type = 'Lock'`, and A's PID in
`pg_blocking_pids(B.pid)` before they proceed. Final state alone is not proof
of a race. The runner starts separate PowerShell worker processes, captures
stdout/stderr and exit codes per session, verifies race evidence and final
states, checks active sessions before cleanup, and verifies fixture counts
after cleanup.

### Ubuntu WSL Docker Engine runner

For the isolated Docker Engine inside Ubuntu WSL, use
`scripts/test_booking_concurrency_ubuntu.sh`; the PowerShell runner above is
Windows/Docker Desktop-specific and must not be used with the Ubuntu Engine.
The Ubuntu runner requires Linux `docker`, Supabase CLI exactly v3.5.0,
`python3`, `findmnt`, `flock`, and `pgrep`. It accepts no historical identity
defaults: pass the values observed from the currently approved runtime.

The runner never starts a stack or applies migrations. Before it can connect it
checks the Ubuntu Unix Docker socket and `/var/lib/docker` ext4 root, the full
Supabase Stack ID and ready owner, project root, CLI endpoint, exact container
ID, Compose project/service labels, named local volume and its Supabase
ownership labels, inspected mounts, loopback Docker publish, PostgreSQL system
identifier, and the temporary JSONC project's `project_id` and `db.port`. The
Docker inventory must contain exactly two containers: the PostgreSQL service
and its Volume Helper. The database is identified by
`com.supabase.service=database` and Compose service `database`; the helper is
identified by `com.supabase.stack-helper=volume` and Compose service
`database-helper`. Both must match the expected Stack ID, data root, and
Compose project. The helper must have no instance label or published host
port, and may mount only the expected shared volume at `/store`. The database
must have exactly the expected data-volume mount and read-only pgsodium key
bind mount, with the key path derived from its instance label. The shared
volume is not identified by a Compose volume label: the runner verifies its
exact CLI-derived name, local driver, `com.supabase.stack-managed=true`, and
`com.supabase.stack-state-root` digest derived from the canonical Supabase
state root and Docker daemon ID. It checks the CLI endpoint
port separately from Docker's published host port; do not assume those values
are equal. It rejects `fixmatch-local`, known Main Local and historical
Disposable stack/container/volume identities, and protected historical ports
55422, 56422, 61422, 58432, 58433, 50655, 63765, 50181, and 63327. It also
requires a local `dockerd` process, the Docker daemon name to match the Ubuntu
host name, an Ubuntu operating-system identity, and the isolated Engine to
contain only those two identified containers; inventory is checked again after
inspection to catch changes during the gate. The configuration must keep
automatic migrations and seeds disabled, `seed.sql_paths` empty, and
declarative `schema_paths` empty.

CLI compatibility limitation: the Ubuntu-installed v3.5.0 binary and the exact
v3.5.0 `stack status --output-format json` payload have not been verified in
this environment. The runner expects `identity.name`, `identity.id`,
`identity.project_root`, `readiness`, `owner`, and
`endpoints.database.sql.{protocol,address,port}`. Its parser rejects absent,
null, or wrong-typed fields; this is a fail-closed check, not evidence that the
installed CLI emits that schema. Verify the pinned v3.5.0 source or a safe
status read on the already-approved isolated stack before relying on this gate.

The runner requires `--confirm-fixture-write` because setup and cleanup mutate
the Disposable database. It runs the guarded setup once only after schema,
fixture-collision, and active-session preflights. It then starts each A/B pair
as two independent `supabase db query` processes and captures separate
stdout, stderr, and exact process exit code files. Each race must emit its
lock-wait evidence through the Session A SQL assertion: A raises an exception
unless it observes the peer's lock wait and blocking PID, and a successful
process exit plus the read-only final-state query is required. Raw stdout and
stderr, including any NOTICE text the CLI forwards, are retained for diagnosis;
the runner does not depend on NOTICE forwarding to prove a race. For CLI v3.5.0,
`db query` uses `--agent no -o json` (not `--output-format json`); SELECT output
is a JSON row array, while a statement with no result columns emits its command
tag. Any failure preserves fixtures and skips cleanup. Cleanup is allowed only
after setup succeeded, exact
post-setup fixture counts pass and the cleanup SQL independently verifies the
fixture UUIDs, emails, relationships, and expected state, all child processes
have exited, and a read-only session check returns zero. The cleanup SQL retains
its own identity, status, application-name, and active-client guards. Logs are
kept under the Ubuntu temporary directory.

Example template only; do not run until the Disposable runtime is approved and
all values below have been obtained from actual inspection:

```bash
export SUPABASE_HOME='<dedicated Ubuntu filesystem state directory>'
export SUPABASE_EXPERIMENTAL_STACK=1
export SUPABASE_TELEMETRY_DISABLED=1
export DO_NOT_TRACK=1

bash scripts/test_booking_concurrency_ubuntu.sh \
  --workdir '<dedicated Ubuntu filesystem project root>' \
  --stack '<exact stack name>' \
  --supabase-home "$SUPABASE_HOME" \
  --project-id '<exact temporary config project_id>' \
  --stack-id '<full 64-character Stack ID>' \
  --compose-project '<exact inspected Compose project label>' \
  --compose-service database \
  --container-id '<full inspected database container ID>' \
  --volume '<exact inspected database volume name>' \
  --mount-destination '<exact inspected container mount destination>' \
  --system-identifier '<read-only PostgreSQL system identifier>' \
  --cli-db-port '<verified Supabase CLI endpoint port>' \
  --published-db-port '<verified Docker loopback published port>' \
  --confirm-fixture-write
```

`--confirm-fixture-write` is not approval to create the Disposable stack or
apply migrations. Obtain those approvals separately. The runner is not a
substitute for migration review, fixture setup approval, or runtime evidence.

The runner also has an identity gate. It requires the exact Stack ID, project
root, reachable owner/readiness, CLI endpoint, Docker database container,
Compose project/service labels, the matching Volume Helper, CLI-derived volume
identity and ownership labels, exact database/helper mounts, loopback published
binding and PostgreSQL system identifier. It rejects any container inventory
other than that PostgreSQL/Volume Helper pair, as well as protected published
ports 55422, 56422, and 61422. Supply Compose label values copied exactly from inspection;
the runner independently derives the expected Compose project and requires the
database service label to be exactly `database`. There is no Compose volume
label argument because the CLI volume is not created with a Compose volume
label. Its default parameters refer to a historical
pre-target runtime and must not be reused unless every value is independently
confirmed for the currently approved Disposable.

Example invocation template, only after the runtime has passed its identity
gate and the user has approved fixture creation and cleanup:

```powershell
$Repo = 'C:\Users\walid\Documents\Project-FixMatch'
$Workdir = '<approved Disposable project root>'
$Stack = '<exact approved Disposable stack name>'
$SupabaseHome = '<dedicated Disposable SUPABASE_HOME>'
$StackId = '<verified full Stack ID>'
$ComposeProject = '<exact com.docker.compose.project label value>'
$ComposeService = '<exact com.docker.compose.service label value>'
$DbContainerId = '<verified full database container ID>'
$DbVolume = '<verified database volume name>'
$SystemIdentifier = '<verified PostgreSQL system identifier>'
$CliDbPort = <verified loopback CLI database endpoint port>

pwsh -NoProfile -File "$Repo\scripts\test_booking_concurrency.ps1" `
  -Workdir $Workdir `
  -Stack $Stack `
  -SupabaseHome $SupabaseHome `
  -ExpectedStackId $StackId `
  -ExpectedComposeProject $ComposeProject `
  -ExpectedComposeService $ComposeService `
  -ExpectedContainerId $DbContainerId `
  -ExpectedVolume $DbVolume `
  -ExpectedSystemIdentifier $SystemIdentifier `
  -ExpectedDbPort $CliDbPort
```

`ExpectedDbPort` is the CLI database endpoint port. The runner separately reads
and validates Docker's published port from the running container. Do not pass
the Docker host port as `ExpectedDbPort` unless it is also the verified CLI
endpoint. The runner's setup creates persistent fixtures; after any failure it
intentionally preserves them. Inspect fixture and session state before any
retry or cleanup.

## Disposable safety and pass criteria

Before any test command:

1. Use a dedicated temporary project directory and a fresh, dedicated
   `SUPABASE_HOME`; select the exact Disposable stack explicitly.
2. Confirm the Docker context and inspect the exact database container, Stack
   ID, Compose labels, mounted volume and loopback port. Confirm the test volume
   differs from Main Local and every known prior Disposable volume.
3. Confirm the CLI endpoint maps to that database container, then verify the
   PostgreSQL system identifier and version using a read-only query.
4. Confirm the complete required migration history and fixture collision
   preflight. Stop if any identity, migration or fixture check is uncertain.
5. Never use a Main Local or Remote database for this plan. Never add `--remote`,
   `--db-url`, linked-project selection, or a Main Local workdir.
6. For concurrency, run only the provided runner after approval. It performs
   setup and cleanup; never launch setup twice. Do not cleanup while any worker
   process or database session is active.

Record pgTAP output, each race's A/B stdout and stderr, both process and CLI
exit codes, backend/blocker PIDs, final booking states, migration history, and
post-cleanup fixture counts. Report **Runtime PASS** only when those real
execution records exist for the identity-verified Disposable stack. Static
inspection, old Local results, a test plan count, or a final booking state alone
must be reported as **NOT VERIFIED**, not PASS.

## Related documentation

`docs/customer_address_concurrency_test_plan.md` covers the separate Customer
Address default-address race and address/booking integration tests. Its
fixture IDs and commands are not the Booking four-race suite in this document.
