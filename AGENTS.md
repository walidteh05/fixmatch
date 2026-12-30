# FixMatch development guide

FixMatch is an undergraduate capstone for Thai home repair bookings.
Keep solutions focused, maintainable and proportionate to the project.

## Start a session

- Treat the user's current requirements and scope as authoritative.
- Read [current status](docs/CURRENT_STATUS.md) at the start of relevant development work.
- Use [README](README.md) for the overview and [business rules](docs/BUSINESS_RULES.md) for affected flows.
- Check branch, HEAD and working tree before editing. Preserve existing user changes.
- Inspect the actual implementation and relevant tests before changing behavior.
- Start read-only when requirements are unclear or the change is high risk.
- Follow targeted references. Avoid repeated repository-wide exploration.
- Report conflicts between requirements, source, tests and documentation.

## Implement

- Keep the Flutter/Dart feature structure under lib/features and shared patterns in lib/app and lib/core.
- Follow existing GoRouter navigation and Riverpod provider lifecycles.
- Reuse widgets, models, repositories and services before adding new ones.
- Keep Supabase RPC, Storage and Realtime integration in the existing layers.
- Preserve Thai UI wording, typography, formatting and role-specific interactions.
- Avoid unrelated refactoring, extra dependencies and unnecessary abstractions.
- Implement focused tests alongside behavior changes when appropriate.

## Protect data and work in progress

- Preserve authorization, participant checks, RLS and private storage boundaries.
- UI visibility alone cannot establish permission. Check the relevant backend contract.
- Never expose secrets or credentials in code, logs, documentation or reports.
- Never execute remote SQL without explicit approval. Local SQL cannot prove deployment.
- Leave unrelated SQL drafts untouched.
- Never stage, commit, push, reset or discard changes unless explicitly requested.

## Verify and hand off

- Format only relevant changed files using the project's conventions.
- Run tests appropriate to scope and risk. Preserve required regression and security tests.
- Review git diff, git diff --check and git status before reporting.
- Inspect new untracked files separately because ordinary diffs omit them.
- Update relevant docs only when meaningful project facts or rules change.
- Report concise results, evidence, unresolved issues and skipped checks.
- Separate automated results, emulator observations and prior owner reports.
- Never claim unexecuted tests passed.
