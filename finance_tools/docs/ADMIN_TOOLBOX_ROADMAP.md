# Sadi Finance Tools — Admin Toolbox Roadmap

Status: implementation baseline, 2026-12-28
Target branch: `work/finance-tools-2026-12-28`

## Non-negotiable reference protection
- Never write to `main`, `finance-tools`, release tags, or any reference-build commit.\n- Current GitHub API integration cannot enable branch protection (403); the app-level write-target guard is not a substitute for formal GitHub rules.
- All source edits, commits, diagnostics, and test builds target this dedicated work branch only.
- Before each source-edit batch, capture and verify a backup ref/commit for the working branch.
- No merge, release, signing-key rotation, production database mutation, or destructive operation without a separate explicit confirmation.
- The app must display the exact target repository and branch before every write.
- No secret/token value may be displayed, logged, uploaded as feedback, or embedded in the APK.

## Product goal
Turn the Android companion app into a phone-first administration console for Sadi Finance. The app should expose powerful tools while enforcing the reference protection rules above.

## Modules

### 1. Overview and diagnostics
- Repository/branch identity and current commit.
- Last known build and CI status, with refresh.
- Local feedback queue and diagnostic report queue.
- Permission health check that explains missing GitHub token scopes without exposing credentials.

### 2. Source control
- Browse repository tree and read text files.
- Search within retrieved files.
- Edit text files with diff preview.
- Commit only to the fixed work branch.
- Create a verified backup branch before editing.
- Explicit confirmation showing path, diff, and target branch before commit.
- Never expose reference branches as write targets.

### 3. Build and test
- List workflow runs and artifacts.
- Trigger test/build workflows only after the token has Actions: write permission.
- Show live status, logs, and APK artifact link.
- Do not publish to stores or release channels automatically.

### 4. App configuration and feature controls
- Read configuration and feature flags from an explicitly supported app-side interface.
- Stage proposed changes and show before/after values.
- No hidden toggles or unsupported runtime patching.

### 5. Data and synchronization diagnostics
- Read-only diagnostics for Supabase connectivity, schema, sync health, and SMS processing counters.
- No raw SMS, OTP, full account number, credentials, or personal transaction payloads in diagnostics.
- Any future data mutation must have a separate confirmation and audit record.
- Installment page, logic, and layout remain out of scope and protected.

### 6. Feedback and issue tracking
- Keep the current local feedback queue.
- Optional issue/PR integration only when permissions are granted and the user explicitly chooses the operation.
- Feedback upload must not contain raw SMS, screenshots, local files, tokens, or account data.\n- Feedback files are written only to `feedback/inbox/` on `work/finance-tools-2026-12-28`, never to `finance-tools`.

### 7. Safety and audit
- Immutable protected-ref allowlist in app code.
- Operation preview, confirmation, result, and timestamp.
- Destructive operations disabled by default.
- Clear rollback instructions for every source commit.

## GitHub permissions
Current known token setup was limited to repository Metadata: read and Contents: read/write. That is sufficient for content browsing/editing and commits, but not guaranteed to support Actions, workflow dispatch, PR management, or repository administration. The app must detect and explain missing permissions rather than silently failing.

Potential additional fine-grained permissions, only if/when those modules are implemented:
- Actions: read (list runs/artifacts), write (dispatch workflows).
- Pull requests: read/write (create/update PRs).
- Issues: read/write (optional issue management).
- Administration: avoid requesting unless a specific required operation is approved; do not request broad admin access by default.

## Delivery sequence
1. Establish this governance contract and reconcile app version metadata.
2. Build the dashboard and permission diagnostics.
3. Add source browser and protected-branch editor with backup + diff + confirmation.
4. Add CI/build monitoring; then optional workflow dispatch after Actions permission is available.
5. Add safe app configuration and read-only data/sync diagnostics through supported app interfaces.
6. Run static analysis, tests, and an Android test build; deliver APK only after successful CI.
7. User tests on device; no merge/release until separately approved.

## Current known implementation gaps
- App currently has only Dashboard, Feedback, and GitHub token settings.
- Feedback upload is hard-coded to `finance-tools`.
- Version badge says 0.1.2 while pubspec says 0.1.1+2.
- No source browser, branch protection UI, CI dashboard, data diagnostics, or feature controls exist.
- `image_picker` is declared but screenshot attachment is not implemented; do not infer that it is.


## Version 0.3.0 implementation status
- Repository browser: implemented for the isolated work branch.
- Text editor: implemented with a confirmation before commit.
- File safeguards: secret-like paths, private keys, keystores and binary files are blocked.
- Backup refs: create a new backup branch from the current work-branch head.
- Branch audit: list branches and compare main/finance-tools heads with the recorded baseline SHAs.
- CI center: inspect recent workflow runs and dispatch the dedicated Finance Tools APK workflow.
- Remaining: GitHub-side branch protection; the current integration returned 403 for protection endpoints.
- Not available without main-app integration: private SMS inbox, local finance database, live account records, production Supabase mutations, and device-local app settings.
