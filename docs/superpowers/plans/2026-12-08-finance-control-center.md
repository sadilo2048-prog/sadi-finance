# Finance Control Center Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a testable daily financial summary to the Sadi Finance dashboard.

**Architecture:** A pure Dart helper calculates metrics from the already-filtered active records and active payment history. The existing dashboard renders those metrics in the current Persian graphite/gold interface; no persistence or sync model changes are needed.

**Tech Stack:** Flutter, Dart, flutter_test.

**Spec:** `docs/superpowers/specs/2026-12-08-finance-control-center-design.md`

## Global Constraints

- Preserve Persian RTL and Jalali calendar behavior.
- Preserve all local and cloud financial data; do not delete or rewrite historical records.
- Keep soft-deleted records out of dashboard totals without deleting raw history.
- Do not change Supabase schema, authentication, backup/restore, or permanent signing.
- Do not add runtime dependencies.

## Review Focus

- Empty data: all metrics render safely with no nearest due or largest commitment.
- Fully paid records: excluded from open commitments and due metrics.
- Soft-deleted records: caller-provided active collections only; verify payment totals use active history.
- Jalali month boundary: first day included, next month's first day excluded.
- Overdue records: nearest due is flagged as overdue rather than silently presented as upcoming.

---

### Task 1: Finance dashboard metrics and UI

**Files:**
- Create: `lib/finance_dashboard_metrics.dart`
- Modify: `lib/main.dart`
- Test: `test/finance_dashboard_metrics_test.dart`
- Modify: `.github/workflows/build-apk.yml`

**Interfaces:**
- Produces `FinanceDashboardMetrics.calculate({required List<Map<String, dynamic>> items, required List<Map<String, dynamic>> paymentHistory, required DateTime monthStart, required DateTime nextMonthStart, required DateTime today})`.
- Produces metrics for remaining balance, paid total, current-month installment remainder, nearest open record, and largest open record.

- [ ] **Step 1: Write failing tests** for current-month boundaries, remaining balances, active payment totals, overdue nearest due, largest commitment, and empty/fully-paid collections.
- [ ] **Step 2: Run the focused test** with `flutter test test/finance_dashboard_metrics_test.dart`; expected failure because the metrics helper does not exist.
- [ ] **Step 3: Implement the pure metrics helper** with null-safe numeric/date parsing and stable tie behavior.
- [ ] **Step 4: Run the focused test**; expected all metrics tests pass.
- [ ] **Step 5: Integrate metrics into the existing dashboard** using current graphite/gold tokens and Jalali month bounds; preserve the existing navigation and list.
- [ ] **Step 6: Add/retain regression tests** for displayed summary values where the widget can be tested without initializing external services.
- [ ] **Step 7: Add `flutter test` to the GitHub Actions validation workflow**, then run the full suite, `flutter analyze --no-fatal-infos`, and the release APK build.
- [ ] **Step 8: Commit the verified phase** and open a draft PR targeting `feature/soft-background-music-controls`; do not merge without user approval and real-device QA.
