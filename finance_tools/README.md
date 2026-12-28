# Sadi Finance Tools

Android administration companion for Sadi Finance. Version 0.2.0 introduces the admin-console foundation alongside the existing local feedback workflow.

See [ADMIN_TOOLBOX_ROADMAP.md](docs/ADMIN_TOOLBOX_ROADMAP.md) for the staged capability plan and mandatory reference-branch safeguards.

## Purpose and strict limits
- Collect a user-written bug report, UI suggestion, or feature request.
- Keep unsent feedback in a local queue on the device.
- When the user explicitly taps Send, create one Markdown file under `feedback/inbox/` on the `work/finance-tools-2026-12-28` branch.
- The assistant reviews those files and makes approved fixes on the same isolated working branch.
- The app never writes to `main` or `finance-tools`, and never creates GitHub Issues or Pull Requests.
- The app never edits source code, runs workflows, changes secrets, modifies production data, or merges/releases anything.
- No SMS inbox reading, parser editing, or diagnostic tools are included.
- Raw SMS, OTPs, screenshots, local files, credentials, and account data are never uploaded.

## GitHub token
Create a fine-grained personal access token limited to this repository:
- Metadata: Read-only
- Contents: Read and write

Issues, Actions, and Secrets permissions are not required. The token is stored only in Android secure storage and is not embedded in source code or the APK.

## Feedback flow
1. The user writes a feedback item in the app.
2. It is saved locally until the user taps Send.
3. The app creates `feedback/inbox/<feedback-id>.md` on `work/finance-tools-2026-12-28`.
4. The app stores the resulting file link in the local queue.
5. The assistant reads the feedback folder and investigates it. Any code fix is separate from the feedback submission and requires the normal project approval workflow.

## Build
The dedicated GitHub Actions workflow generates Android platform files in this directory and builds:
`finance_tools/build/app/outputs/flutter-apk/app-release.apk`

## Governance
Never merge, release, overwrite or modify Sadi Finance reference branches without explicit user approval. Back up and verify the experimental branch before each code change.
