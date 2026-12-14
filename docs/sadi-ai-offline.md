# Sadi AI — Offline Assistant

Version: 0.3.3+13
Implementation branch: `feature/advanced-financial-reports`

## Product contract
- No OpenAI API, paid model, external AI service, Edge Function, or AI subscription is used.
- All analysis runs locally in the Flutter application.
- Financial data is read from the existing in-memory `items` and `history` collections.
- No database schema, Supabase sync, backup, authentication, notification scheduling, or local storage key is changed by Sadi AI.
- The stable `feature/bank-navigation-redesign` branch remains untouched.

## Included capabilities
- Persian chat-style Q&A for balances, installments, debts, bank balances, payment history, arrears, and payment priorities.
- Current outstanding balance analysis.
- Upcoming due-date and overdue detection.
- Estimated 30-day payment pressure using open-item remaining balances and due dates.
- Suggested payment order: earliest due date first, then larger remaining balance.
- Six-month payment-history trend and month-over-month comparison.
- Local risk/insight cards.
- Privacy explanation in the UI and suggested prompt chips.

## Calculation rules
- Remaining amount per item: `max(amount - paid, 0)`.
- Payment totals and monthly trend: sum `history.amount` by `history.date`.
- Do not add item-level `paid` to payment-history totals; that double-counts.
- 30-day pressure is an estimate based on remaining amounts of open records due in the next 30 days. It is not a forecast of income, fees, interest, or a full amortization schedule.
- Historical debt balances cannot be reconstructed from current item snapshots.

## Limitations
- This is a deterministic offline assistant, not a generative language model.
- It recognizes supported Persian finance topics and prompt patterns; arbitrary free-form reasoning is not equivalent to GPT.
- Chat messages are session-only and are not uploaded or persisted.
- Recommendations are informational and should not be treated as financial advice.

## Verification
- Unit tests cover remaining balances, avoiding double counting, overdue/upcoming detection, priority order, Persian answers, and monthly payment aggregation.
- APK must pass the GitHub Actions analyze/build workflow before being offered for installation.
- User must test the APK on-device before any merge.
