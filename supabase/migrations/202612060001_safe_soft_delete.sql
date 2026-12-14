-- Sadi Finance: safe cloud soft deletion
-- Run this migration in Supabase SQL Editor before installing this app build.

alter table public.finance_items
  add column if not exists deleted_at timestamptz null;

create index if not exists finance_items_user_deleted_idx
  on public.finance_items (user_id, deleted_at);

-- Keep row-level security in force; this only grants the authenticated role
-- the column-level update capability needed by the app's soft-delete sync.
grant select, insert, update on table public.finance_items to authenticated;
