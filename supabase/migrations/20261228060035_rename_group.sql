-- Anyone in a group can rename it. A function rather than a plain update, because the
-- policy on groups refuses other people's updates while someone is shopping.

create function public.rename_group(target_group uuid, new_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if char_length(trim(new_name)) not between 1 and 100 then
    raise exception 'Names can be up to 100 characters.';
  end if;
  if not private.is_member(target_group) then
    raise exception 'You''re not in that stall any more.';
  end if;
  update public.groups set name = trim(new_name) where id = target_group;
end;
$$;
revoke execute on function public.rename_group from public, anon;
grant execute on function public.rename_group to authenticated;
