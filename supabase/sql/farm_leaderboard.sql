drop function if exists public.yarnhub_get_farm_leaderboard();
create function public.yarnhub_get_farm_leaderboard()
returns table(
  rank bigint,user_id uuid,username text,display_name text,country text,
  farm_name text,farm_level integer,available_fp bigint,lifetime_fp bigint,
  harvest_count bigint,today_farm_sale_points integer,badges jsonb
)
language sql stable security definer set search_path=''
as $function$
  with harvest_totals as (
    select s.farm_id,count(*)::bigint as sales from app_private.yarnhub_farm_harvest_sales s group by s.farm_id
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
    from public.yarnhub_farms f join public.profiles pr on pr.id=f.user_id
    left join harvest_totals h on h.farm_id=f.id
    left join today_points tp on tp.user_id=f.user_id
    where (select auth.uid()) is not null and pr.username is distinct from 'system_1'
  )
  select r.position,r.user_id,r.username,r.display_name,r.country,r.farm_name,r.level,
    r.available_fp,r.lifetime_fp,r.harvest_count,r.today_farm_sale_points,coalesce(b.badges,'[]'::jsonb)
  from ranked r
  left join lateral (
    select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('key',a.achievement_key,'title',d.title,'icon',d.badge_icon) order by a.earned_at) as badges
    from app_private.yarnhub_farm_achievements a
    join (values
      ('first_harvest','First Harvest','🌱'),('ten_harvests','Active Farmer','🧺'),
      ('level_100','Farming Expert','🌿'),('level_500','Master Farmer','🏅'),
      ('watermelon_harvest','Watermelon King','🍉'),('millionaire_farmer','Millionaire Farmer','💰'),
      ('level_1000','Legendary Farmer','👑')
    ) as d(achievement_key,title,badge_icon) on d.achievement_key=a.achievement_key
    where a.user_id=r.user_id
  ) b on true
  where r.position<=100 or r.user_id=(select auth.uid())
  order by r.position;
$function$;
revoke all on function public.yarnhub_get_farm_leaderboard() from public,anon;
grant execute on function public.yarnhub_get_farm_leaderboard() to authenticated;
