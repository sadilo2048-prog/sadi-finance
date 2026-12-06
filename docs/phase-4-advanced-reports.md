# Sadi Finance — Phase 4: Advanced Financial Reports

Status: implementation plan, based on the device-tested 0.3.2+12 branch.

## Safety and compatibility
- Base all work on `feature/bank-navigation-redesign` at commit `9e3a18f0cd78ac797aa866d4fbcc2a22c320e3b9`.
- Do not modify the stable branch or merge the existing draft PR.
- Do not change Supabase schema, sync/backup behavior, local storage keys, or the item/payment data model for reporting.
- Reports are read-only and derived from the existing `items` and `history` collections.

## Existing functionality to preserve
- Current summary cards for total remaining balance, installment balance, ordinary debt balance, and total recorded payments.
- Existing bank/category breakdowns, interactive donut charts, bank detail dialogs, and payment history list.
- Existing Persian labels, Solar Hijri dates, and Toman formatting.

## Phase 4 scope

### 4.1 Reporting filters
- Add a report period selector: all time, current month, previous month, current year, and custom date range.
- Apply the selected period consistently to payment-history totals and payment lists using each history row's `date`.
- Show the selected range and the number of matching payment records.
- Keep current outstanding balances clearly labeled as current snapshots; do not imply that historical debt balances can be reconstructed from current item rows.

### 4.2 Analytics
- Add monthly paid-amount totals from the payment history.
- Add a monthly trend chart and category/bank breakdown for payments within the selected period.
- Preserve the existing current-balance charts; distinguish them from payment-flow analytics.

### 4.3 Export
- Generate a Persian PDF report with selected period, summary, bank/category breakdown, and payment rows.
- Generate an Excel workbook with separate summary and payment-history sheets.
- Share/export files through Android's native share sheet.
- Use only local data; export must work offline.

## Data rules
- Payment flow comes from `history`: `amount`, `date`, `title`, and `id`.
- Current outstanding balance comes from each item: `max(amount - paid, 0)`.
- Current item due dates are not payment dates.
- Never sum item-level `paid` together with payment-history rows for the same metric; that would double-count.
- Use inclusive local calendar dates for custom date filtering.
- Empty datasets must render a useful empty state and export a valid empty report.

## Acceptance checks
- All-time totals match the existing payment history.
- Current-month and custom-range totals include only payment rows in range.
- No payment is counted twice.
- Existing dashboard, add/edit/delete, payment entry, Google sign-in, sync, backup, reminders, and bank navigation remain unchanged.
- Analyze/build workflow succeeds before an APK is offered for device testing.
- User tests the APK before any merge.
