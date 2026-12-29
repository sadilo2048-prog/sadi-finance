# Sadi Finance Global Admin — Scope and Implementation Plan

**Status:** Approved scope; implementation not yet complete  
**Decision date:** 2026-12-29  
**Working branch:** `feature/sadi-finance-global-admin-2026-12-29`  
**Pre-change snapshot:** `backup/sadi-finance-global-admin-pre-2026-12-29`

## Product decision

The floating control is only the entry point. The actual product is a global, context-aware administration center for Sadi Finance. It must manage the application itself, not merely its floating button.

## Main experience

1. **Global command center:** searchable actions and modules, recent activity, health/errors, and current page context.
2. **Context-aware administration:** opening the panel from a page selects that page's module and exposes relevant actions.
3. **Module registry:** every feature declares its capabilities, permission level, data dependencies, and risk class. Unsupported actions are visibly unavailable rather than simulated.
4. **Three access levels:** Observe, Manage, Developer. The user can switch levels; sensitive operations still require a separate confirmation.
5. **Audit trail:** record who/what action was requested, target, time, result, and rollback reference where available. Never log passwords, tokens, OTPs, raw bank SMS, full account numbers, or other secrets.

## Module coverage

- Dashboard: cards, visibility, ordering, layout presets, display filters, and refresh.
- Debts and receivables: inspect cases, history, status, filters, and reversible archive/restore; financial edits require confirmation.
- Banks and cards: inspect accounts and presentation settings; account identity changes require explicit confirmation.
- Bank SMS: parser diagnostics, sanitized fixtures, sender-rule review, duplicate/conflict detection, and test runs. Never upload raw SMS or OTPs.
- Reports: filters, date ranges, export settings, and report generation.
- Notifications: schedules, categories, and delivery diagnostics.
- Sync and backup: status, last success, retries, conflict review, backup/restore verification. Restore and overwrite are high-risk actions.
- Appearance and layout: registered app-wide themes, accent colors, typography scale, density, card visibility/order, and reset.
- Developer tools: diagnostics, logs with secret redaction, feature flags, test launch, branch/commit/CI status, and a controlled change-request workflow.

## Protected area

The installments page and installment business logic remain untouched under the existing project rule. The admin may inspect diagnostics and show status, but must not alter installment layout or logic unless the user separately changes that restriction with explicit approval.

## Change and risk policy

- Low risk: local reversible presentation preferences may apply immediately and offer undo.
- Medium risk: settings affecting notifications, parser configuration, or sync behavior require a clear preview and confirmation.
- High risk: changing/deleting financial records, account identity, sync conflict resolution, backup restore, permissions, schema, or production data requires explicit confirmation, a before-state snapshot, and an audit record. Prefer soft-delete/archive over destructive deletion.
- No silent mutation of financial records.
- No operation is advertised as available until implemented and tested.

## Developer workflow

- Runtime APK cannot hot-edit its own Dart source. Code changes must go through a dedicated GitHub feature branch.
- Before every expansion, create/verify a backup branch from the exact current commit.
- Run Flutter tests, analyzer, and APK build. Add separate CI coverage for `finance_tools/`; the main app workflow currently does not validate that companion app independently.
- Inspect test/build logs and retry safe fixes when appropriate.
- Keep every pull request Draft until reviewed. Never merge, publish, overwrite `main`, or alter reference builds without explicit user approval.
- Do not change Supabase production schema/data as part of the admin UI work.

## Acceptance criteria

1. Floating control opens the global admin, not a button-settings menu.
2. The current module is identified reliably, with a manual module switcher and global search.
3. Every module clearly distinguishes available actions, read-only diagnostics, and not-yet-implemented actions.
4. User-facing presentation settings persist and can be reset.
5. Sensitive actions have preview, explicit confirmation, and audit history.
6. Installment UI and business logic remain unchanged.
7. Automated tests cover the module registry, permission gates, confirmation gates, audit events, and appearance persistence.
8. Both app and companion Tools workflows pass CI before a test APK is offered.
9. No merge or release occurs without the user's separate approval.
