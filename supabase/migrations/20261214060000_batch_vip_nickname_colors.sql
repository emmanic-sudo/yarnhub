create or replace function public.yarnhub_get_nickname_colors(p_user_ids uuid[])
returns table(user_id uuid,nickname_color text)
language sql stable security definer set search_path='' as $$
 select p.id,coalesce(p.nickname_color,'#f0cf83')
 from public.profiles p
 where p.id=any(coalesce(p_user_ids,'{}'::uuid[]))
 and exists(select 1 from app_private.yarnhub_vip_memberships m where m.user_id=p.id and (m.expires_at is null or m.expires_at>now()));
$$;
revoke all on function public.yarnhub_get_nickname_colors(uuid[]) from public;
grant execute on function public.yarnhub_get_nickname_colors(uuid[]) to anon,authenticated;
