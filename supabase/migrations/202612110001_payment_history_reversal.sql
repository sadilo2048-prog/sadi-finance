-- Sadi Finance: preserve cancelled payment state in the cloud ledger.
-- Apply this migration to the Sadi Finance Supabase project before syncing 0.4.12+32.

alter table public.payment_history
  add column if not exists reversed_at timestamptz;

create index if not exists payment_history_user_reversed_idx
  on public.payment_history (user_id, reversed_at)
  where reversed_at is not null;

comment on column public.payment_history.reversed_at is
  'When set, this original positive payment transaction was cancelled. The row remains in the audit ledger and is excluded from paid totals.';
