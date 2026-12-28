-- Deletes the caller's account. Leaving each group first hands over or closes the ones
-- they run. Deleting the sign-in then removes their profile and devices, and takes their
-- name off things they added.

create function public.delete_account() returns void
language plpgsql security definer set search_path = '' as $$
declare
  joined uuid;
begin
  for joined in
    select group_id from public.group_members where user_id = (select auth.uid()) order by group_id
  loop
    perform public.leave_group(joined);
  end loop;
  delete from auth.users where id = (select auth.uid());
end;
$$;
revoke execute on function public.delete_account from public, anon;
grant execute on function public.delete_account to authenticated;
