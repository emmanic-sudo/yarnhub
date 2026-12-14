
-- Restrict direct member-rank progress reads to the authenticated owner.
drop policy if exists "Rank progress is public" on public.yarnhub_member_rank_progress;
create policy "Members can read their own rank progress"
on public.yarnhub_member_rank_progress
for select to authenticated
using (user_id = (select auth.uid()));

revoke select on table public.yarnhub_member_rank_progress from anon;
grant select on table public.yarnhub_member_rank_progress to authenticated;

-- Public profile rank summary never returns another member's active seconds.
create or replace function public.yarnhub_get_member_rank_summary(p_username text)
returns jsonb language plpgsql stable security definer
set search_path to ''
as $function$
declare
 v_member_id uuid;
 v_progress public.yarnhub_member_rank_progress%rowtype;
 v_viewer_id uuid := (select auth.uid());
begin
 if v_viewer_id is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p
 where lower(p.username)=lower(trim(coalesce(p_username,''))) limit 1;
 if v_member_id is null then return null; end if;
 select * into v_progress from public.yarnhub_member_rank_progress rp where rp.user_id=v_member_id;
 if not found then
  return jsonb_build_object('active_seconds',case when v_viewer_id=v_member_id then 0 else null end,
   'lifetime_points',0,'seasonal_points',0,'forum_contributions',0,'current_rank',1);
 end if;
 return jsonb_build_object(
  'active_seconds',case when v_viewer_id=v_member_id then v_progress.active_seconds else null end,
  'lifetime_points',v_progress.lifetime_points,'seasonal_points',v_progress.seasonal_points,
  'forum_contributions',v_progress.forum_contributions,'current_rank',v_progress.current_rank);
end
$function$;
revoke all on function public.yarnhub_get_member_rank_summary(text) from public, anon;
grant execute on function public.yarnhub_get_member_rank_summary(text) to authenticated;

-- The longest-online list exposes member order only, never exact active time.
create or replace function public.yarnhub_get_longest_online_ranking()
returns table(user_id uuid)
language plpgsql stable security definer
set search_path to ''
as $function$
declare v_uid uuid := (select auth.uid());
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 return query
 select rp.user_id from public.yarnhub_member_rank_progress rp
 join public.profiles p on p.id=rp.user_id
 where rp.active_seconds>0 and lower(p.username)<>'system_1'
 order by rp.active_seconds desc,rp.user_id limit 50;
end
$function$;
revoke all on function public.yarnhub_get_longest_online_ranking() from public, anon;
grant execute on function public.yarnhub_get_longest_online_ranking() to authenticated;
