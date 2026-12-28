-- Whoever opened a group (created_by) can remove people from it.

create function public.remove_member(target_group uuid, member uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.groups
  where id = target_group and created_by = (select auth.uid()) and private.is_member(id)
  for update;
  if not found then
    raise exception 'Only the person who runs this stall can remove people.';
  end if;
  if member = (select auth.uid()) then
    raise exception 'You can''t remove yourself. Leave the stall instead.';
  end if;

  delete from public.group_members where group_id = target_group and user_id = member;
  if not found then
    return;
  end if;

  -- A new code, so they can't come straight back with the old one.
  update public.groups
  set invite_code = private.new_invite_code(),
      shopping_started_at = case when shopper_id = member then null else shopping_started_at end,
      shopper_id = nullif(shopper_id, member)
  where id = target_group;
end;
$$;
revoke execute on function public.remove_member from public, anon;
grant execute on function public.remove_member to authenticated;

-- Same as before, except that a group whose owner leaves goes to whoever joined first.
create or replace function public.leave_group(target_group uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  next_owner uuid;
begin
  -- Waits for anyone else leaving or joining, so the last one out is really the last.
  perform 1 from public.groups where id = target_group for update;

  delete from public.group_members where group_id = target_group and user_id = (select auth.uid());
  if not found then
    return;
  end if;

  select user_id into next_owner from public.group_members
  where group_id = target_group order by joined_at, user_id limit 1;

  if next_owner is null then
    delete from public.groups where id = target_group;
  else
    update public.groups
    set created_by = case when created_by = (select auth.uid()) then next_owner else created_by end,
        shopping_started_at = case when shopper_id = (select auth.uid()) then null else shopping_started_at end,
        shopper_id = nullif(shopper_id, (select auth.uid()))
    where id = target_group;
  end if;
end;
$$;

-- Groups whose owner has already left.
update public.groups g
set created_by = (
  select user_id from public.group_members where group_id = g.id order by joined_at, user_id limit 1
)
where not exists (
  select 1 from public.group_members where group_id = g.id and user_id = g.created_by
);
