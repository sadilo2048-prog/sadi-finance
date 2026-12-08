# Finance Control Center — Design

## Intent
Make the Sadi Finance home screen a useful daily financial overview so the user can see remaining exposure and the next actions without opening several tabs.

## Goals
- Keep the existing Persian RTL, Jalali dates, graphite/gold visual identity, and current navigation.
- Preserve the existing remaining-balance and paid-total calculations.
- Add current Jalali-month installment obligations, the nearest open due date (including overdue items), and the largest open commitment.
- Derive metrics from active items and active payment history only; never count soft-deleted items or their payments.
- Keep calculations deterministic and independently testable without new runtime dependencies.

## Non-goals
- No database or Supabase schema changes.
- No change to backup/restore or cloud-sync behavior.
- No charts, forecast model, or new navigation in this phase.

## Approaches considered
1. Calculate everything inline in the dashboard builder. This is the smallest diff but makes date and deletion edge cases hard to test.
2. Add a pure Dart metrics helper and keep rendering in the existing dashboard. This isolates business calculations, allows deterministic tests, and preserves the existing app structure.
3. Build a new dashboard state-management layer. This would add complexity and is not justified for the current scope.

## Selected approach
Use approach 2. The helper accepts active items, active payment history, the current Jalali-month date bounds, and a reference date; it returns typed metrics. The existing dashboard renders the result using current design tokens and components. This is the least invasive testable path.

## Constraints and acceptance
- Persian labels and Jalali calendar remain.
- A paid-off or soft-deleted record does not appear as an open obligation.
- Month totals include only unpaid remainder of installment records whose due dates fall inside the current Jalali month.
- Nearest due is the earliest due date among open records; overdue records are flagged as overdue.
- Largest commitment is the open record with the greatest remaining amount.
- Existing data format, IDs, Supabase tables, and stable app signing remain unchanged.
- Run Flutter tests, analysis, and a release APK build before marking the phase verified. Real-device QA remains separate.
