# Sadi Finance Tools

Android-first administration companion for Sadi Finance. Version 0.3.0 adds a repository browser/editor, isolated commits, backup branch creation, branch audit, and a GitHub Actions build center.

## Administration modules
- Browse repository folders and text files on the isolated work branch.
- Search file names, inspect source, edit code/config/docs/tests, preview the destination and commit directly to the work branch.
- Create immutable-by-convention backup refs before major changes.
- Inspect branches and compare protected reference heads against their recorded baseline SHAs.
- View recent GitHub Actions runs and dispatch the dedicated Finance Tools APK workflow.
- Submit feedback to `feedback/inbox/` on the isolated work branch.

## Safety boundaries
- All app-originated writes are pinned to `work/finance-tools-2026-12-28`.
- `main` and `finance-tools` are never write targets.
- No merge, release, branch deletion, file deletion, production database mutation, or secret management is exposed.
- Files that look like credentials, private keys, keystores, binary artifacts, or environment secrets are blocked from the editor.
- Every source edit requires an explicit in-app confirmation before commit.
- Backup branches are created from the current work-branch commit and are not overwritten.
- The branch protections on GitHub are not yet formally enabled; the app guard is not a substitute for server-side protection.

## Token permissions
Create a fine-grained personal access token limited to this repository:
- Metadata: Read-only
- Contents: Read and write
- Actions: Read and write (needed only to run and inspect the dedicated build workflow)

Do not grant Secrets, Administration, or unrelated repository permissions. The token is stored in Android secure storage and is never embedded in source code or APK assets.

## Important limits
This companion app can manage repository code and CI, but it cannot directly inspect or mutate private data inside the separately installed Sadi Finance app. Live SMS inboxes, account balances, transaction records, and Supabase production data require an explicit authenticated integration inside the main app. No raw SMS, OTP, full account number, or secret is uploaded by this companion.

The installment UI/logic and all reference builds remain protected by project policy. Editing an installment-related file on the work branch is possible only as an experimental code change, and must not be merged or installed as a production change without separate review and approval.

## Build
The dedicated workflow generates Android platform files in this directory and builds:
`finance_tools/build/app/outputs/flutter-apk/app-release.apk`
