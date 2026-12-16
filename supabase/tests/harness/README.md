# Existing Auth User Profile Backfill test harness

This harness creates a fresh Supabase Stack in the current user's TEMP directory, applies only the ten approved prerequisites, exercises the Target migration's four preflight failures, seeds historical Auth users without profiles, applies the Target migration, and runs the historical, Target, and seven prerequisite regression suites.

## Prerequisites

- Windows PowerShell 5.1 or newer.
- Supabase CLI with local Stack support (`SUPABASE_EXPERIMENTAL_STACK=1`).
- Docker Desktop or Docker Engine running and accessible to the current, non-elevated user.
- The repository migration and test files listed by the harness.
- Enough free local ports and disk space for a separate Supabase Stack.

The script sets `SUPABASE_TELEMETRY_DISABLED=1` and `DO_NOT_TRACK=1` only for its child CLI processes and restores the calling process environment when it exits.

## Run

From the repository root in a normal Windows PowerShell session:

```powershell
& .\scripts\test_existing_auth_user_profile_backfill.ps1
```

The script chooses a unique `fbh-<id>` Stack name and a new directory under `$env:TEMP`. It writes a minimal project config there and copies the ten prerequisite migrations. It stages the Target migration only after the prerequisite history is verified. It does not modify repository migration or test files.

## Expected results

The final summary reports `PASS` for each of these steps:

1. Repository file and migration-set checks.
2. Stack identity gate, including generated Stack name, TEMP project root, ready status, loopback DB endpoint, Docker database container labels, and protected-port exclusion.
3. Ten prerequisite migrations applied to that Stack.
4. Target pending before the conflict tests.
5. Four preflight conflicts rejected with SQLSTATE `23514`; each leaves the Target pending and the captured fixture/function snapshot unchanged.
6. Fixture cleanup, with both temporarily relaxed foreign keys restored and validated.
7. Four historical Auth users present with no profiles before Target application.
8. Target migration applied on the new Stack, followed by the historical test (17 assertions), Target test (50 assertions), and all seven named regression suites.
9. Final migration-history, profile consistency, trigger, function security, and grant checks.

The process exits `0` only if every step passes. Any setup, identity, migration, SQLSTATE, history, test, or postcondition failure exits nonzero and prevents dependent steps from running.

## Safety behavior

- Every Supabase CLI invocation supplies the generated `--workdir` and `--stack` explicitly.
- The script creates and uses only its own uniquely named Stack. It refuses a preexisting generated TEMP path, a non-loopback DB endpoint, a mismatched project root or Stack identity, an unexpected Docker database container, or a protected host port.
- Before database-affecting actions, it rechecks Stack status and the Docker container identity. The only endpoints permitted are loopback endpoints discovered from that new Stack.
- Ports `55422` (Main Local), `56422` (existing Disposable), and `61422` (coverage Stack) are excluded and checked again against the CLI endpoint and Docker port binding.
- No Remote target is used. The harness does not run `db reset`, `db push`, or `--remote`.
- Fixture SQL is generated inside the new TEMP workdir and sent only to the identity-verified database container. No `session_replication_role` override is used.
- The harness never deletes a Stack or a TEMP directory. In `finally`, it stops the Stack only after re-verifying its generated Stack identity and Docker database container ownership. If ownership cannot be confirmed, it leaves resources intact and reports `BLOCKED`.
- TEMP workdir and `harness.log` are retained for diagnosis. Logs contain step summaries and redacted errors, not generated database credentials or keys.
- No repository files are staged, committed, or changed by the test run.

## Troubleshooting

- **Docker unavailable or permission denied:** Start Docker Desktop for the current user and rerun from a normal, non-administrator PowerShell session. The harness stops at setup if Docker is inaccessible.
- **Supabase CLI permission or telemetry error:** The harness disables telemetry for its child processes. Check that the CLI is callable by the current user; do not change ACLs as part of this test.
- **Port or Stack identity gate fails:** Read the final summary and the retained `harness.log`. Do not change a port to a protected Stack or reuse an existing Stack. Resolve the local Docker/port issue, then rerun to get a new generated Stack identity.
- **Preflight or pgTAP fails:** The harness exits nonzero, prints the failing step, and retains its TEMP project/log. Inspect the recorded SQLSTATE or test output and investigate the migration/test contract before rerunning. Do not apply the Target to Main Local or another existing Stack.
- **Cleanup is `BLOCKED`:** The harness intentionally leaves resources untouched when ownership cannot be verified. Inspect the recorded generated Stack name and TEMP project path manually; do not use broad Stack or TEMP deletion commands.

## Files created at runtime

The migration copy, temporary Supabase config, generated fixture SQL, and log live under the unique TEMP workdir. No additional checked-in SQL fixture is required: fixtures are isolated to that run and created only after the Stack identity gate.
