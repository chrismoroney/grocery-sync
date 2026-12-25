-- Last call: the shopper rings a bell when they're nearly done. Also the pieces that let
-- phones be notified when a trip starts or the bell rings.

alter table public.groups add column last_call_at timestamptz;
grant update (last_call_at) on public.groups to authenticated;

-- A last call belongs to one trip. Doing this here also covers older versions of the app,
-- which don't know about the column.
create function private.clear_last_call() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.shopper_id is null
    or new.shopper_id is distinct from old.shopper_id
    or new.shopping_started_at is distinct from old.shopping_started_at
  then
    new.last_call_at := null;
  end if;
  return new;
end;
$$;
create trigger clear_last_call before update on public.groups
for each row execute function private.clear_last_call();

-- Phones that asked to be notified. Only reachable through the functions below.
create table public.devices (
  token text primary key check (token ~ '^[0-9a-f]{64,200}$'),
  user_id uuid not null references public.profiles on delete cascade,
  bundle_id text not null check (char_length(bundle_id) between 1 and 155),
  -- Apps run from Xcode get tokens for Apple's sandbox.
  is_sandbox boolean not null,
  updated_at timestamptz not null default now()
);
create index on public.devices (user_id);
alter table public.devices enable row level security;
revoke all on public.devices from anon, authenticated;
grant select, delete on public.devices to service_role;

create function public.register_device(device_token text, app_bundle_id text, sandbox boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then
    raise exception 'You need to be signed in.';
  end if;
  -- A phone belongs to whoever signed in on it last.
  insert into public.devices (token, user_id, bundle_id, is_sandbox)
  values (lower(device_token), (select auth.uid()), app_bundle_id, sandbox)
  on conflict (token) do update
  set user_id = excluded.user_id, bundle_id = excluded.bundle_id,
      is_sandbox = excluded.is_sandbox, updated_at = now();
end;
$$;

create function public.unregister_device(device_token text) returns void
language sql security definer set search_path = '' as $$
  delete from public.devices where token = lower(device_token) and user_id = (select auth.uid());
$$;

-- What has been announced, so a retry can't notify people twice.
create table private.announcements (
  group_id uuid not null references public.groups on delete cascade,
  kind text not null,
  event_at timestamptz not null,
  announced_at timestamptz not null default now(),
  primary key (group_id, kind, event_at)
);
create index on private.announcements (group_id, kind, announced_at);
alter table private.announcements enable row level security;

-- Called by the "announce" Edge Function. Returns the phones to notify, once per event,
-- and nothing if the caller isn't the one shopping or it is old news.
create function public.claim_announcement(target_group uuid, caller uuid, announcement text)
returns table (token text, bundle_id text, is_sandbox boolean, group_name text, shopper_name text)
language plpgsql security definer set search_path = '' as $$
declare
  trip public.groups;
  happened_at timestamptz;
begin
  select * into trip from public.groups where id = target_group and shopper_id = caller;
  if announcement = 'trip_started' and trip.shopping_started_at > now() - interval '30 minutes' then
    happened_at := trip.shopping_started_at;
  elsif announcement = 'last_call' and trip.last_call_at > now() - interval '4 minutes' then
    happened_at := trip.last_call_at;
  else
    return;
  end if;

  -- Tapping the button on and off shouldn't pester everyone.
  if exists (
    select 1 from private.announcements a
    where a.group_id = target_group and a.kind = announcement
      and a.announced_at > now() - interval '10 minutes'
  ) then
    return;
  end if;

  insert into private.announcements (group_id, kind, event_at)
  values (target_group, announcement, happened_at) on conflict do nothing;
  if not found then
    return;
  end if;

  return query
    select d.token, d.bundle_id, d.is_sandbox, trip.name, p.name
    from public.group_members m
    join public.devices d on d.user_id = m.user_id
    join public.profiles p on p.id = caller
    where m.group_id = target_group and m.user_id <> caller;
end;
$$;

revoke execute on function private.clear_last_call from public;
revoke execute on function public.register_device, public.unregister_device from public, anon;
grant execute on function public.register_device, public.unregister_device to authenticated;
revoke execute on function public.claim_announcement from public, anon, authenticated;
grant execute on function public.claim_announcement to service_role;
