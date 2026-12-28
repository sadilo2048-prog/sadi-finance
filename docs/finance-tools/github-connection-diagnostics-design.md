# Sadi Finance Tools — GitHub Connection Diagnostics

Date: 2026-12-28

## Intent
Make the independent Android companion app reliably reach GitHub and explain connection failures so a user can distinguish missing Android network permission, invalid credentials, insufficient repository permissions, rate limits, DNS/network failures, TLS failures, and GitHub service errors.

## Current findings
- The APK is generated from a fresh Flutter Android template in GitHub Actions.
- The workflow changes the application ID but does not ensure the release manifest declares `android.permission.INTERNET`. A release APK without that permission cannot make the HTTPS requests used by feedback submission.
- Saving a token only writes it to secure storage; it does not validate the token.
- Feedback submission currently collapses all thrown exceptions into one generic network message.
- The production/reference app and its branches must remain untouched.

## Approaches
1. Add only the INTERNET permission. Smallest fix, but it leaves token and permission diagnosis opaque.
2. Add INTERNET permission plus a read-only GitHub diagnostic flow and typed error classification. Recommended: directly addresses both the likely release-build blocker and future troubleshooting without creating test issues or changing production data.
3. Move feedback submission through a server proxy. Rejected for this milestone: adds infrastructure and secret management when direct fine-grained PAT access is already the chosen model.

## Design
- Keep the companion app independent and keep all changes on `fix/finance-tools-github-diagnostics-2026-12-28`.
- Preserve a backup branch from the exact pre-change `finance-tools` commit.
- Ensure the generated Android main manifest contains INTERNET permission and assert this in CI before release build.
- Add a testable `GitHubDiagnostics` service. It performs read-only GET checks for the authenticated user, repository metadata, and the repository's issue list. It never creates or edits an issue.
- A successful diagnostic explicitly says that issue creation permission is not proven by a read-only check; actual write permission is checked only when the user sends feedback.
- Classify 401, 403, 404, rate limit, 5xx, timeout, DNS/socket, TLS handshake, and unexpected errors separately.
- Display a manual “Test GitHub connection” action, visible progress, and a readable result. Saving a token must not be presented as a verified connection.
- Preserve the local feedback queue and allow retry after failures.
- Never display, log, or upload the token. Never upload raw SMS, OTPs, screenshots, or local files.

## Non-goals
- No changes to the Sadi Finance main app, installment logic, reference branches, Supabase, or user financial data.
- No automatic merge, release, or production update.
- No issue creation as part of the diagnostic test.
