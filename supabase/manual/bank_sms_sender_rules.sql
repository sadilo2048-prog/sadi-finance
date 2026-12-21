-- Pending deployment script for user-scoped bank SMS sender rules.
-- Do not run against production until explicitly approved.
create table if not exists public.bank_sms_sender_rules (
  user_id uuid not null references auth.users(id) on delete cascade,
  sender_key text not null,
  sender_type text not null check (sender_type in ('numeric', 'named')),
  bank_name text not null,
  revision bigint not null default 1 check (revision > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, sender_key),
  check (length(trim(sender_key)) > 0),
  check (length(trim(bank_name)) > 0)
);

alter table public.bank_sms_sender_rules enable row level security;

drop policy if exists "Users manage their own bank SMS sender rules"
  on public.bank_sms_sender_rules;
create policy "Users manage their own bank SMS sender rules"
  on public.bank_sms_sender_rules
  for all
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

revoke all on table public.bank_sms_sender_rules from anon;
grant select, insert, update, delete
  on table public.bank_sms_sender_rules to authenticated;

comment on table public.bank_sms_sender_rules is
  'Per-user numeric and named SMS sender identity rules; contains no SMS bodies or financial account data.';
