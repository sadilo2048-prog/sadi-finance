# Sadi Finance Tools GitHub Diagnostics Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Fix release network access and provide read-only GitHub connectivity diagnostics with actionable errors.

**Architecture:** Add a small injectable HTTP diagnostic service, test it with Flutter's existing `http/testing.dart`, integrate it into the GitHub tab, and enforce INTERNET permission in the generated Android release manifest.

**Tech Stack:** Flutter/Dart, `http`, `flutter_test`, GitHub REST API v3, GitHub Actions.

**Spec:** `docs/finance-tools/github-connection-diagnostics-design.md`

## Global Constraints
- Work only on `fix/finance-tools-github-diagnostics-2026-12-28`.
- Preserve backup branch `backup/finance-tools-pre-github-diagnostics-2026-12-28`.
- Do not change main/reference branches, installment logic, or the main Sadi Finance app.
- Do not log or expose the token.
- Diagnostic requests are read-only; never create a test issue.
- Preserve locally queued feedback after any failure.

## Review Focus
- Token with valid identity but no repository access must not be reported as connected.
- GitHub 403 rate-limit responses must not be confused with ordinary permission denial.
- DNS/socket, TLS, and timeout failures must have distinct messages.
- Successful read-only checks must not falsely promise that issue creation permission was verified.
- Release manifest must include INTERNET permission, not only debug/profile manifests.

---

### Task 1: Diagnostic service and tests

**Files:**
- Create: `finance_tools/lib/github_diagnostics.dart`
- Create: `finance_tools/test/github_diagnostics_test.dart`

**Interfaces:**
- Produce `GitHubDiagnostics.check({required String token, String repository = 'sadilo2048-prog/sadi-finance'}) -> Future<GitHubDiagnosticResult>`.
- Produce `GitHubDiagnostics.describeException(Object error) -> String` and `GitHubDiagnostics.describeResponse(http.Response response) -> String`.
- Result exposes status, message, username, HTTP status, and `isConnected`.

- [ ] Write tests for successful read-only identity/repository/issues checks, 401, 403, 404, rate limit, 5xx, socket, TLS, and timeout.
- [ ] Run tests and confirm they fail because the service does not yet exist.
- [ ] Implement the minimal injectable service and typed result.
- [ ] Run focused tests and the full Flutter test suite.

### Task 2: App integration and release permission

**Files:**
- Modify: `finance_tools/lib/main.dart`
- Modify: `.github/workflows/finance-tools-apk.yml`

- [ ] Add a manual connection-test button and progress/result display to the GitHub tab.
- [ ] Make saved-token state distinct from verified-connection state.
- [ ] Use typed diagnostics for feedback-send exceptions and HTTP responses; retain local queue on failure.
- [ ] Ensure generated main AndroidManifest.xml includes `android.permission.INTERNET`.
- [ ] Add a CI assertion that the release manifest contains INTERNET permission.
- [ ] Allow the workflow to build this feature branch while keeping checkout pinned to the triggering branch.
- [ ] Run `flutter analyze --no-fatal-infos`, `flutter test`, and release APK build in GitHub Actions.

### Task 3: Review and handoff

- [ ] Inspect changed files and branch diff.
- [ ] Verify backup and working branch heads.
- [ ] Report exact CI run, APK artifact, and remaining manual device test.
- [ ] Do not merge or modify reference branches.
