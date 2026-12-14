-- Preserve overpayment audit metadata when older app versions sync payment_history.
create or replace function public.preserve_payment_allocation_metadata()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  if tg_op = 'INSERT' then
    if new.current_applied_amount is null then new.current_applied_amount := new.amount; end if;
    if new.allocation_details is null then new.allocation_details := '[]'::jsonb; end if;
    if new.unallocated_amount is null then new.unallocated_amount := 0; end if;
  else
    if new.current_applied_amount is null then new.current_applied_amount := old.current_applied_amount; end if;
    if (new.allocation_details is null or new.allocation_details = '[]'::jsonb)
       and old.allocation_details is not null and old.allocation_details <> '[]'::jsonb then
      new.allocation_details := old.allocation_details;
    end if;
    if (new.unallocated_amount is null or new.unallocated_amount = 0)
       and old.unallocated_amount > 0 then
      new.unallocated_amount := old.unallocated_amount;
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists payment_history_preserve_allocation_metadata on public.payment_history;
create trigger payment_history_preserve_allocation_metadata
before insert or update on public.payment_history
for each row execute function public.preserve_payment_allocation_metadata();
