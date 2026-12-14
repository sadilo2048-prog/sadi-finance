alter table public.finance_items
  add column if not exists case_id text;
