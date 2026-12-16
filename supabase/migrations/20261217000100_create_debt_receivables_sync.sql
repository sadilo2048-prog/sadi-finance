-- Independent cloud storage for debt overpayment receivables.
-- This migration creates NEW tables only. It does not alter finance_items,
-- payment_history, installment logic, or existing sync tables.

create table if not exists public.debt_receivables (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  party_id text,
  source_debt_client_id text,
  title text not null,
  amount bigint not null check (amount > 0),
  settled_amount bigint not null default 0
    check (settled_amount >= 0 and settled_amount <= amount),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (user_id, client_id)
);

create table if not exists public.debt_receivable_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  receivable_client_id text not null,
  transaction_type text not null
    check (transaction_type in ('collection', 'reversal')),
  title text not null default '',
  amount bigint not null check (amount > 0),
  occurred_at timestamptz not null,
  reversed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, client_id),
  constraint debt_receivable_transactions_parent_fk
    foreign key (user_id, receivable_client_id)
    references public.debt_receivables(user_id, client_id)
    on delete cascade
);

create index if not exists debt_receivables_user_updated_idx
  on public.debt_receivables(user_id, updated_at);
create index if not exists debt_receivable_transactions_user_updated_idx
  on public.debt_receivable_transactions(user_id, updated_at);
create index if not exists debt_receivable_transactions_parent_idx
  on public.debt_receivable_transactions(user_id, receivable_client_id);

alter table public.debt_receivables enable row level security;
alter table public.debt_receivable_transactions enable row level security;

drop policy if exists debt_receivables_select_own on public.debt_receivables;
create policy debt_receivables_select_own on public.debt_receivables
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists debt_receivables_insert_own on public.debt_receivables;
create policy debt_receivables_insert_own on public.debt_receivables
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists debt_receivables_update_own on public.debt_receivables;
create policy debt_receivables_update_own on public.debt_receivables
  for update to authenticated using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
drop policy if exists debt_receivables_delete_own on public.debt_receivables;
create policy debt_receivables_delete_own on public.debt_receivables
  for delete to authenticated using (auth.uid() = user_id);

drop policy if exists debt_receivable_transactions_select_own on public.debt_receivable_transactions;
create policy debt_receivable_transactions_select_own on public.debt_receivable_transactions
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists debt_receivable_transactions_insert_own on public.debt_receivable_transactions;
create policy debt_receivable_transactions_insert_own on public.debt_receivable_transactions
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists debt_receivable_transactions_update_own on public.debt_receivable_transactions;
create policy debt_receivable_transactions_update_own on public.debt_receivable_transactions
  for update to authenticated using (auth.uid() = user_id)
  with check (auth.uid() = user_id);
drop policy if exists debt_receivable_transactions_delete_own on public.debt_receivable_transactions;
create policy debt_receivable_transactions_delete_own on public.debt_receivable_transactions
  for delete to authenticated using (auth.uid() = user_id);

grant select, insert, update, delete on public.debt_receivables to authenticated;
grant select, insert, update, delete on public.debt_receivable_transactions to authenticated;

comment on table public.debt_receivables is
  'Independent receivable records, including debt overpayment surplus. No dependency on installment tables.';
comment on table public.debt_receivable_transactions is
  'Independent collection and reversal history for debt receivables.';
