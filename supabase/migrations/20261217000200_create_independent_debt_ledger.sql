-- Independent debt/receivable ledger. This migration creates NEW tables only.
-- It never alters finance_items, payment_history, or installment-related objects.
-- Apply only after the user confirms the active Supabase project and database backup.

create table if not exists public.debt_cases (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  party_client_id text not null,
  party_name text not null,
  status text not null default 'active'
    check (status in ('active', 'archived')),
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (user_id, client_id)
);

-- Keep one non-deleted case per party while retaining deleted history.
create unique index if not exists debt_cases_one_live_case_per_party_idx
  on public.debt_cases(user_id, party_client_id)
  where deleted_at is null;

create table if not exists public.debt_case_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  case_client_id text not null,
  direction text not null check (direction in ('payable', 'receivable')),
  title text not null default '',
  amount bigint not null check (amount > 0),
  settled_amount bigint not null default 0
    check (settled_amount >= 0 and settled_amount <= amount),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (user_id, client_id),
  unique (user_id, case_client_id, client_id),
  constraint debt_case_entries_case_fk
    foreign key (user_id, case_client_id)
    references public.debt_cases(user_id, client_id)
    on delete cascade
);

create table if not exists public.debt_case_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  case_client_id text not null,
  entry_client_id text,
  transaction_type text not null check (transaction_type in (
    'debt_created', 'receivable_created', 'payment', 'collection',
    'overpayment', 'reversal', 'adjustment'
  )),
  amount bigint not null check (amount > 0),
  occurred_at timestamptz not null,
  occurred_timezone text not null default 'UTC',
  occurred_offset_minutes smallint not null default 0
    check (occurred_offset_minutes between -840 and 840),
  note text not null default '',
  reverses_transaction_client_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, client_id),
  unique (user_id, case_client_id, client_id),
  constraint debt_case_transactions_case_fk
    foreign key (user_id, case_client_id)
    references public.debt_cases(user_id, client_id)
    on delete cascade,
  constraint debt_case_transactions_entry_fk
    foreign key (user_id, case_client_id, entry_client_id)
    references public.debt_case_entries(user_id, case_client_id, client_id)
    on delete restrict,
  constraint debt_case_transactions_reversal_fk
    foreign key (user_id, case_client_id, reverses_transaction_client_id)
    references public.debt_case_transactions(user_id, case_client_id, client_id)
    on delete restrict
);

create index if not exists debt_cases_user_updated_idx
  on public.debt_cases(user_id, updated_at);
create index if not exists debt_case_entries_case_idx
  on public.debt_case_entries(user_id, case_client_id, updated_at);
create index if not exists debt_case_transactions_case_time_idx
  on public.debt_case_transactions(user_id, case_client_id, occurred_at);
create index if not exists debt_case_transactions_user_updated_idx
  on public.debt_case_transactions(user_id, updated_at);

alter table public.debt_cases enable row level security;
alter table public.debt_case_entries enable row level security;
alter table public.debt_case_transactions enable row level security;

drop policy if exists debt_cases_select_own on public.debt_cases;
create policy debt_cases_select_own on public.debt_cases
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists debt_cases_insert_own on public.debt_cases;
create policy debt_cases_insert_own on public.debt_cases
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists debt_cases_update_own on public.debt_cases;
create policy debt_cases_update_own on public.debt_cases
  for update to authenticated using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists debt_case_entries_select_own on public.debt_case_entries;
create policy debt_case_entries_select_own on public.debt_case_entries
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists debt_case_entries_insert_own on public.debt_case_entries;
create policy debt_case_entries_insert_own on public.debt_case_entries
  for insert to authenticated with check (auth.uid() = user_id);
drop policy if exists debt_case_entries_update_own on public.debt_case_entries;
create policy debt_case_entries_update_own on public.debt_case_entries
  for update to authenticated using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- Transaction history is append-only: corrections are new adjustment/reversal
-- events, so the original amount, date and weekday can always be reconstructed.
drop policy if exists debt_case_transactions_select_own on public.debt_case_transactions;
create policy debt_case_transactions_select_own on public.debt_case_transactions
  for select to authenticated using (auth.uid() = user_id);
drop policy if exists debt_case_transactions_insert_own on public.debt_case_transactions;
create policy debt_case_transactions_insert_own on public.debt_case_transactions
  for insert to authenticated with check (auth.uid() = user_id);

grant select, insert, update on public.debt_cases to authenticated;
grant select, insert, update on public.debt_case_entries to authenticated;
grant select, insert on public.debt_case_transactions to authenticated;

comment on table public.debt_cases is
  'One continuous debt/receivable case per stable party identity; archive and reopen without losing history.';
comment on table public.debt_case_entries is
  'Independent payable and receivable entries inside a debt case.';
comment on table public.debt_case_transactions is
  'Append-only payment, collection, adjustment and reversal history with recorded timezone and UTC offset.';
