-- Sadi Finance: auditable installment overpayment allocation.
-- Apply in Supabase SQL Editor before using app version 0.4.14+34 with cloud sync.
alter table public.payment_history add column if not exists current_applied_amount bigint, add column if not exists allocation_details jsonb not null default '[]'::jsonb, add column if not exists unallocated_amount bigint not null default 0;
update public.payment_history set current_applied_amount=amount where current_applied_amount is null;
alter table public.payment_history alter column current_applied_amount set not null;
alter table public.payment_history add constraint payment_history_current_applied_nonnegative check(current_applied_amount>=0);
alter table public.payment_history add constraint payment_history_unallocated_nonnegative check(unallocated_amount>=0);
alter table public.payment_history add constraint payment_history_allocations_array check(jsonb_typeof(allocation_details)='array');
comment on column public.payment_history.allocation_details is 'Auditable installment allocations for an overpayment, including before/after paid balances and applied amounts.';
