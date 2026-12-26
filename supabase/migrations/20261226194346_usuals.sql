-- The usuals: what each group buys again and again, offered as one-tap adds.

create table public.usuals (
  group_id uuid not null references public.groups on delete cascade,
  -- Ignores capitals and extra spaces, so "milk" and "Milk " count together.
  name_key text not null,
  name text not null,
  times_bought integer not null default 1,
  last_bought_at timestamptz not null default now(),
  primary key (group_id, name_key)
);

alter table public.usuals enable row level security;
revoke all on public.usuals from anon, authenticated;
grant select, delete on public.usuals to authenticated;

create policy "See usuals" on public.usuals
for select to authenticated using (private.is_member(group_id));

create policy "Forget usuals" on public.usuals
for delete to authenticated using (private.is_member(group_id));

-- Something counts as bought when it leaves the basket. Checking an item off isn't enough,
-- because it can be unchecked and checked again.
create function private.remember_bought() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  clean_name text := trim(regexp_replace(old.name, '\s+', ' ', 'g'));
begin
  -- Deleting a whole group deletes its items too; there is nothing to remember then.
  if clean_name <> '' and exists (select 1 from public.groups where id = old.group_id) then
    insert into public.usuals as u (group_id, name_key, name)
    values (old.group_id, lower(clean_name), clean_name)
    on conflict (group_id, name_key) do update
    set name = excluded.name, times_bought = u.times_bought + 1, last_bought_at = now();
  end if;
  return null;
end;
$$;
revoke execute on function private.remember_bought from public;

create trigger remember_bought after delete on public.items
for each row when (old.is_checked) execute function private.remember_bought();

-- Learning one always comes with a change to items, which is announced already.
create trigger announce_change after delete on public.usuals
for each row execute function private.announce_change();
