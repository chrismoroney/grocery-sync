-- People, groups, and the shared list.

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null check (char_length(name) between 1 and 50)
);

create table public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 100),
  invite_code text not null unique,
  created_by uuid references public.profiles on delete set null,
  created_at timestamptz not null default now(),
  -- Who is at the store right now, if anyone.
  shopper_id uuid references public.profiles on delete set null,
  shopping_started_at timestamptz
);
create index on public.groups (created_by);
create index on public.groups (shopper_id);

create table public.group_members (
  group_id uuid not null references public.groups on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);
create index on public.group_members (user_id);

create table public.items (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups on delete cascade,
  name text not null check (char_length(name) between 1 and 200),
  is_checked boolean not null default false,
  created_by uuid references public.profiles on delete set null,
  created_at timestamptz not null default now()
);
create index on public.items (group_id, created_at);
create index on public.items (created_by);

-- Helpers. Kept out of the public schema so the API doesn't expose them. They skip
-- row level security because the policies on group_members would otherwise recurse.

create schema private;
grant usage on schema private to authenticated;

create function private.is_member(target_group uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.group_members
    where group_id = target_group and user_id = (select auth.uid())
  );
$$;

create function private.shares_group_with(other_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.group_members mine
    join public.group_members theirs using (group_id)
    where mine.user_id = (select auth.uid()) and theirs.user_id = other_user
  );
$$;

-- 8 characters, without ones that look alike (0/O, 1/I/L).
create function private.new_invite_code() returns text
language sql volatile set search_path = '' as $$
  select string_agg(
    substr('ABCDEFGHJKMNPQRSTUVWXYZ23456789', 1 + get_byte(extensions.gen_random_bytes(1), 0) % 31, 1), ''
  )
  from generate_series(1, 8);
$$;

create function private.create_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, name) values (
    new.id,
    left(coalesce(
      nullif(trim(new.raw_user_meta_data ->> 'name'), ''),
      nullif(split_part(new.email, '@', 1), ''),
      'Someone'
    ), 50)
  );
  return new;
end;
$$;

create trigger create_profile after insert on auth.users
for each row execute function private.create_profile();

revoke execute on all functions in schema private from public;
grant execute on function private.is_member, private.shares_group_with to authenticated;

-- Creating and joining a group touch rows the caller can't write directly.

create function public.create_group(group_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  new_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'You need to be signed in.';
  end if;
  insert into public.groups (name, invite_code, created_by)
  values (trim(group_name), private.new_invite_code(), (select auth.uid()))
  returning id into new_id;
  insert into public.group_members (group_id, user_id) values (new_id, (select auth.uid()));
  return new_id;
end;
$$;

create function public.join_group(code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  found_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'You need to be signed in.';
  end if;
  select id into found_id from public.groups
  where invite_code = upper(regexp_replace(code, '[^A-Za-z0-9]', '', 'g'));
  if found_id is null then
    raise exception 'That invite code doesn''t match any group.';
  end if;
  insert into public.group_members (group_id, user_id) values (found_id, (select auth.uid()))
  on conflict do nothing;
  return found_id;
end;
$$;

revoke execute on function public.create_group, public.join_group from public, anon;
grant execute on function public.create_group, public.join_group to authenticated;

-- Access. Signed-out visitors get nothing; members get only what the app needs.

revoke all on public.profiles, public.groups, public.group_members, public.items from anon, authenticated;
grant select on public.profiles, public.groups, public.group_members, public.items to authenticated;
grant update (shopper_id, shopping_started_at) on public.groups to authenticated;
grant insert (id, group_id, name, created_by, created_at) on public.items to authenticated;
grant update (is_checked) on public.items to authenticated;
grant delete on public.items to authenticated;

alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.items enable row level security;

create policy "See yourself and people in your groups" on public.profiles
for select to authenticated
using (id = (select auth.uid()) or private.shares_group_with(id));

create policy "See your groups" on public.groups
for select to authenticated using (private.is_member(id));

create policy "Start your own trip or end one" on public.groups
for update to authenticated using (private.is_member(id))
with check (private.is_member(id) and (shopper_id is null or shopper_id = (select auth.uid())));

create policy "See members of your groups" on public.group_members
for select to authenticated using (private.is_member(group_id));

create policy "See items" on public.items
for select to authenticated using (private.is_member(group_id));

create policy "Add items as yourself" on public.items
for insert to authenticated
with check (private.is_member(group_id) and created_by = (select auth.uid()));

create policy "Check off items" on public.items
for update to authenticated using (private.is_member(group_id)) with check (private.is_member(group_id));

create policy "Delete items" on public.items
for delete to authenticated using (private.is_member(group_id));

-- Live updates: tell everyone viewing a group to refetch when something changes.

create function private.announce_change() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  changed_group uuid;
begin
  if tg_table_name = 'groups' then
    changed_group := new.id;
  elsif tg_op = 'DELETE' then
    changed_group := old.group_id;
  else
    changed_group := new.group_id;
  end if;
  perform realtime.send('{}'::jsonb, 'changed', 'group:' || changed_group, true);
  return null;
end;
$$;
revoke execute on function private.announce_change from public;

create trigger announce_change after insert or update or delete on public.items
for each row execute function private.announce_change();
create trigger announce_change after update on public.groups
for each row execute function private.announce_change();
create trigger announce_change after insert on public.group_members
for each row execute function private.announce_change();

create policy "Listen to your groups" on realtime.messages
for select to authenticated
using (
  extension = 'broadcast'
  and exists (
    select 1 from public.group_members
    where user_id = (select auth.uid()) and 'group:' || group_id = (select realtime.topic())
  )
);
