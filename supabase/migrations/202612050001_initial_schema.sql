-- Sadi Finance: multi-user cloud data foundation
-- Run this migration in the Supabase SQL Editor for the project.

create extension if not exists pgcrypto;

create table if not exists public.finance_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  title text not null,
  item_type text not null check (item_type in ('قسط', 'بدهی')),
  amount bigint not null check (amount > 0),
  paid bigint not null default 0 check (paid >= 0 and paid <= amount),
  due_at timestamptz not null,
  category text not null default 'شخصی',
  bank text not null default 'بدون بانک',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, client_id)
);

create table if not exists public.payment_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_id text not null,
  item_client_id text not null,
  title text not null,
  amount bigint not null check (amount > 0),
  paid_at timestamptz not null,
  created_at timestamptz not null default now(),
  unique (user_id, client_id),
  constraint payment_history_item_owner_fk
    foreign key (user_id, item_client_id)
    references public.finance_items (user_id, client_id)
    on delete cascade
);

create index if not exists finance_items_user_due_idx
  on public.finance_items (user_id, due_at);

create index if not exists payment_history_user_paid_at_idx
  on public.payment_history (user_id, paid_at desc);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists finance_items_set_updated_at on public.finance_items;
create trigger finance_items_set_updated_at
before update on public.finance_items
for each row execute function public.set_updated_at();

alter table public.finance_items enable row level security;
alter table public.payment_history enable row level security;

drop policy if exists "Users manage their own finance items" on public.finance_items;
create policy "Users manage their own finance items"
on public.finance_items
for all
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists "Users manage their own payment history" on public.payment_history;
create policy "Users manage their own payment history"
on public.payment_history
for all
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

comment on table public.finance_items is
  'Sadi Finance installment and debt records. Each row is isolated by authenticated user.';
comment on table public.payment_history is
  'Sadi Finance payment ledger. Rows are isolated by authenticated user.';
