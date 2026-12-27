-- Notes on items, and what to do when the store is out of something.

alter table public.items
  add column note text check (char_length(note) between 1 and 200),
  -- Null normally. "waiting" once the shopper says it's out, then "swap" or "skip" once
  -- someone answers. Only means something during the current trip.
  add column out_status text check (out_status in ('waiting', 'swap', 'skip')),
  add column swap text check (char_length(swap) between 1 and 200);
grant update (note, out_status, swap) on public.items to authenticated;

-- Whatever wasn't bought goes back to normal for the next trip. Doing this here also
-- covers older versions of the app.
create function private.reset_out_items() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.items set out_status = null, swap = null
  where group_id = new.id and not is_checked and out_status is not null;
  return null;
end;
$$;
revoke execute on function private.reset_out_items from public;

create trigger reset_out_items after update on public.groups
for each row when (
  new.shopper_id is distinct from old.shopper_id
  or new.shopping_started_at is distinct from old.shopping_started_at
) execute function private.reset_out_items();
