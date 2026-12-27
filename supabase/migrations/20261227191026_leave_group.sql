-- Leaving a group. Whoever leaves last takes the group with them, since nobody could
-- reach it any more.

create function public.leave_group(target_group uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  -- Waits for anyone else leaving or joining, so the last one out is really the last.
  perform 1 from public.groups where id = target_group for update;

  delete from public.group_members where group_id = target_group and user_id = (select auth.uid());
  if not found then
    return;
  end if;

  if exists (select 1 from public.group_members where group_id = target_group) then
    update public.groups set shopper_id = null, shopping_started_at = null
    where id = target_group and shopper_id = (select auth.uid());
  else
    delete from public.groups where id = target_group;
  end if;
end;
$$;
revoke execute on function public.leave_group from public, anon;
grant execute on function public.leave_group to authenticated;

create trigger announce_departure after delete on public.group_members
for each row execute function private.announce_change();
