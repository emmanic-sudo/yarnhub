create or replace function public.yarnhub_is_profile_cosmetics_admin()
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    return false;
  end if;
  return app_private.yarnhub_is_profile_admin();
end;
$$;
revoke all on function public.yarnhub_is_profile_cosmetics_admin() from public, anon;
grant execute on function public.yarnhub_is_profile_cosmetics_admin() to authenticated;
