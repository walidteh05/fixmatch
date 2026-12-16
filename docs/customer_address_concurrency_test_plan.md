# Customer Address Default Concurrency Test Plan

## Validation status

- **Phase 1 User-reported Runtime:** Session A observed Session B blocked by a row lock; both sessions committed; Address B became the sole default; the outsider address was unchanged; cleanup and post-cleanup counts passed. Customer Address RPC regression passed 41/41 on the revised suite. These are the project owner's results, not a claim of Remote verification.
- **Phase 1 historical test revisions:** An earlier Customer Address RPC revision passed 23/23; the later 25-assertion revision was superseded by the 41-assertion regression suite. Keep these counts as history only.
- **Phase 2 User-reported Local Runtime:** Migration `20261208140000_customer_address_rpcs_coordinates` was applied on Local. `customer_address_rpcs.sql` passed 41/41, `technician_service_categories_read_rpc.sql` passed 17/17, and `customer_address_coordinates_rpc.sql` passed 33/33. The Phase 2 booking/address concurrency Session A and B runs passed, cleanup committed, and fixture verification returned `COUNT = 0`; no concurrency session remained. These results apply to Local only and do not verify Remote.
- **Codex-verified Phase 2 Local test:** After adding the two coordinate-column privilege assertions, `customer_address_coordinates_rpc.sql` passed 35/35 on Local target `127.0.0.1:55422`. The other Phase 2 regression and concurrency results above remain project-owner-reported. No Remote database was used or verified.

## Scope and target

This test checks two separate PostgreSQL backends concurrently calling
`public.set_default_address(uuid)` for two addresses owned by the same synthetic
customer. Run only on the Supabase Local project after confirming the DB target
is `127.0.0.1:55422` and the project is `fixmatch-local`. Do not use `--remote`.

The test is not a pass unless Session A observes Session B as `active`, waiting
on `Lock`, with `pg_blocking_pids(B_PID)` containing A's actual backend PID.
Finding `FOR UPDATE` in a function definition or seeing only the final state is
not evidence of a runtime lock wait.

## Fixture namespace

Repository scan namespace: `99100000-0000-4000-8000-000000000001` through
`99100000-0000-4000-8000-000000000103`. It is distinct from the fixture UUIDs
in the existing test files. Database collision checking is performed by the
Setup script at runtime; do not run setup unless that preflight is reviewed and
passes.

| Object | Fixture identity |
|---|---|
| Customer Auth User/Profile | `99100000-0000-4000-8000-000000000001` |
| Control Auth User/Profile | `99100000-0000-4000-8000-000000000002` |
| Address A (initial default) | `99100000-0000-4000-8000-000000000101` |
| Address B (competing/final default) | `99100000-0000-4000-8000-000000000102` |
| Outsider control address | `99100000-0000-4000-8000-000000000103` |

Emails use `address-default-v2-…@example.invalid`. Setup checks user/profile IDs,
emails, and address IDs before insertion. It aborts without writes on collision.

## Preconditions

1. Confirm Local Supabase status and target before each CLI invocation. Expected
   DB endpoint: `127.0.0.1:55422`; expected project: `fixmatch-local`.
2. Confirm migrations `20261206050000_customer_address_rpcs` and
   `20261206060000_customer_address_customer_role` are already applied. Do not
   apply migrations as part of this test.
3. Confirm the repository migration contains the three Address RPCs and
   `authenticated` EXECUTE grant; this is not runtime evidence.
4. Run Setup once only after approving its collision guard:

   ```powershell
   supabase.cmd db query --local --workdir "C:\Users\walid\Documents\Project-FixMatch" --file "supabase/tests/customer_address_concurrency_setup.sql"
   ```

   Setup creates synthetic users and three synthetic addresses in one
   transaction. Initial state is A default, B not default, outsider default.

## Two-session procedure

Open two separate PowerShell terminals. Each command must start its own CLI
process/backend. Do not combine the scripts into one CLI call.

1. In Terminal A, start Session A and leave it running:

   ```powershell
   supabase.cmd db query --local --workdir "C:\Users\walid\Documents\Project-FixMatch" --file "supabase/tests/customer_address_concurrency_a.sql"
   ```

   A prints its backend PID, calls the RPC for Address A, then changes its
   `application_name` to `fixmatch-address-default-v2-a-locked` only after the
   RPC returns. Both SQL scripts set the synthetic customer's
   `request.jwt.claim.sub` for `auth.uid()`; the direct Local CLI backend keeps
   catalog visibility for the blocking probe. Its open transaction retains the profile row lock. It polls for
   B and raises an exception unless B is active, waiting on a Lock, and blocked
   by A's PID. A commits only after that evidence is observed.

2. While A remains active (before its 180-second deadline), immediately run
   Terminal B:

   ```powershell
   supabase.cmd db query --local --workdir "C:\Users\walid\Documents\Project-FixMatch" --file "supabase/tests/customer_address_concurrency_b.sql"
   ```

   B prints its backend PID, waits until A advertises its locked phase, then
   calls the RPC for Address B. A must observe B's distinct PID and true
   `pg_blocking_pids()` relationship. B can finish the RPC only after A commits.
   B checks in-transaction that its address is the sole default, then commits.

3. Treat timeout, SQL error, missing lock-wait evidence, same backend PID,
   missing `SESSION_A_COMMITTED`/`SESSION_B_COMMITTED`, or wrong final state as
   FAIL. Preserve terminal stdout, stderr, exit codes, and both printed PIDs.

## Read-only postcondition check

After both sessions commit, inspect the state on Local only. Expected:

- Address B is the only default for customer `…0001`.
- Address A is not default.
- Exactly one customer address has `is_default = true`.
- Outsider address `…0103` remains owned by user `…0002`, is still default,
  and retains its fixture fields.
- No rows belonging to other users were changed.

This postcondition alone does not prove concurrency; the blocking evidence from
Session A is mandatory.

## Cleanup

Review `customer_address_concurrency_cleanup.sql` before running:

```powershell
supabase.cmd db query --local --workdir "C:\Users\walid\Documents\Project-FixMatch" --file "supabase/tests/customer_address_concurrency_cleanup.sql"
```

Cleanup checks exact Auth User/Profile identities, address IDs, owners, expected
final default flags, and absence of related bookings before its first DELETE.
If any check differs, it raises and performs no deletion. It deletes only the
three listed address IDs with owner predicates, then the two matching Auth User
IDs and emails; Profile deletion is the existing Auth FK cascade.

Do not run cleanup before collecting postcondition evidence. Preserve session
outputs/PIDs and post-cleanup read-only evidence. Phase 2 booking/address
concurrency uses the separate `customer_address_booking_concurrency_*` scripts;
its reported Session A/B results and cleanup status are Local-only and do not
replace this Phase 1 default-address concurrency evidence.
