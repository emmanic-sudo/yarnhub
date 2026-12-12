create or replace function public.yarnhub_get_farm_leaderboard()
returns table(
  rank bigint, user_id uuid, username text, display_name text, country text,
  farm_name text, farm_level integer, available_fp bigint, lifetime_fp bigint,
  harvest_count bigint, today_farm_sale_points integer
)
language sql stable security definer set search_path=''
as $function$
  with harvest_totals as (
    select s.farm_id,count(*)::bigint as sales
    from app_private.yarnhub_farm_harvest_sales s group by s.farm_id
  ),
  today_points as (
    select p.user_id,p.farm_sale_points from app_private.yarnhub_member_day_points p
    where p.competition_date=(pg_catalog.now() at time zone 'utc')::date
  ),
  ranked as (
    select row_number() over (
      order by f.lifetime_fp desc,f.level desc,coalesce(h.sales,0) desc,f.created_at asc,f.id
    ) as position,
    f.user_id,pr.username,pr.display_name,pr.country,f.farm_name,f.level,f.available_fp,
    f.lifetime_fp,coalesce(h.sales,0)::bigint as harvest_count,
    coalesce(tp.farm_sale_points,0)::integer as today_farm_sale_points
    from public.yarnhub_farms f
    join public.profiles pr on pr.id=f.user_id
    left join harvest_totals h on h.farm_id=f.id
    left join today_points tp on tp.user_id=f.user_id
    where (select auth.uid()) is not null and pr.username is distinct from 'system_1'
  )
  select position,user_id,username,display_name,country,farm_name,level,available_fp,
    lifetime_fp,harvest_count,today_farm_sale_points
  from ranked
  where position<=100 or user_id=(select auth.uid())
  order by position;
$function$;
revoke all on function public.yarnhub_get_farm_leaderboard() from public,anon;
grant execute on function public.yarnhub_get_farm_leaderboard() to authenticated;
