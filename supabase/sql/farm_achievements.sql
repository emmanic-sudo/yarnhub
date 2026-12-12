create table if not exists app_private.yarnhub_farm_achievements (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  achievement_key text not null,
  earned_at timestamptz not null default pg_catalog.now(),
  constraint yarnhub_farm_achievements_user_key unique(user_id,achievement_key),
  constraint yarnhub_farm_achievements_key_check check (achievement_key in (
    'first_harvest','ten_harvests','level_100','level_500','watermelon_harvest','millionaire_farmer','level_1000'
  ))
);
alter table app_private.yarnhub_farm_achievements enable row level security;
revoke all on app_private.yarnhub_farm_achievements from public,anon,authenticated;

create or replace function app_private.yarnhub_award_farm_achievement(p_user_id uuid,p_key text)
returns void language sql security definer set search_path=''
as $function$
  insert into app_private.yarnhub_farm_achievements(user_id,achievement_key)
  select p_user_id,p_key
  where p_user_id is not null
    and p_key in ('first_harvest','ten_harvests','level_100','level_500','watermelon_harvest','millionaire_farmer','level_1000')
  on conflict(user_id,achievement_key) do nothing;
$function$;
revoke all on function app_private.yarnhub_award_farm_achievement(uuid,text) from public,anon,authenticated;

create or replace function app_private.yarnhub_award_after_farm_sale()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_sales bigint;
begin
  select count(*) into v_sales from app_private.yarnhub_farm_harvest_sales where user_id=new.user_id;
  if v_sales>=1 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'first_harvest'); end if;
  if v_sales>=10 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'ten_harvests'); end if;
  if new.crop_key='watermelon' then perform app_private.yarnhub_award_farm_achievement(new.user_id,'watermelon_harvest'); end if;
  return new;
end;
$function$;
revoke all on function app_private.yarnhub_award_after_farm_sale() from public,anon,authenticated;
drop trigger if exists yarnhub_farm_achievement_after_sale on app_private.yarnhub_farm_harvest_sales;
create trigger yarnhub_farm_achievement_after_sale after insert on app_private.yarnhub_farm_harvest_sales
for each row execute function app_private.yarnhub_award_after_farm_sale();

create or replace function app_private.yarnhub_award_after_farm_progress()
returns trigger language plpgsql security definer set search_path=''
as $function$
begin
  if new.level>=100 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'level_100'); end if;
  if new.level>=500 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'level_500'); end if;
  if new.level>=1000 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'level_1000'); end if;
  if new.lifetime_fp>=1000000 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'millionaire_farmer'); end if;
  return new;
end;
$function$;
revoke all on function app_private.yarnhub_award_after_farm_progress() from public,anon,authenticated;
drop trigger if exists yarnhub_farm_achievement_after_progress on public.yarnhub_farms;
create trigger yarnhub_farm_achievement_after_progress
after insert or update of level,lifetime_fp on public.yarnhub_farms
for each row execute function app_private.yarnhub_award_after_farm_progress();

do $backfill$
declare r record; v_sales bigint;
begin
  for r in select user_id,level,lifetime_fp from public.yarnhub_farms loop
    if r.level>=100 then perform app_private.yarnhub_award_farm_achievement(r.user_id,'level_100'); end if;
    if r.level>=500 then perform app_private.yarnhub_award_farm_achievement(r.user_id,'level_500'); end if;
    if r.level>=1000 then perform app_private.yarnhub_award_farm_achievement(r.user_id,'level_1000'); end if;
    if r.lifetime_fp>=1000000 then perform app_private.yarnhub_award_farm_achievement(r.user_id,'millionaire_farmer'); end if;
    select count(*) into v_sales from app_private.yarnhub_farm_harvest_sales where user_id=r.user_id;
    if v_sales>=1 then perform app_private.yarnhub_award_farm_achievement(r.user_id,'first_harvest'); end if;
    if v_sales>=10 then perform app_private.yarnhub_award_farm_achievement(r.user_id,'ten_harvests'); end if;
    if exists(select 1 from app_private.yarnhub_farm_harvest_sales where user_id=r.user_id and crop_key='watermelon') then
      perform app_private.yarnhub_award_farm_achievement(r.user_id,'watermelon_harvest');
    end if;
  end loop;
end;
$backfill$;

create or replace function public.yarnhub_get_farm_achievements(p_username text default null)
returns table(
  achievement_key text,title text,description text,badge_icon text,
  earned boolean,earned_at timestamptz,progress_value bigint,target_value bigint
)
language plpgsql stable security definer set search_path=''
as $function$
declare v_target uuid; v_self boolean;
begin
  if (select auth.uid()) is null then raise exception 'Sign in to view farm achievements.'; end if;
  if p_username is null or pg_catalog.btrim(p_username)='' then
    v_target := (select auth.uid());
  else
    select id into v_target from public.profiles where username=pg_catalog.lower(pg_catalog.btrim(p_username));
    if v_target is null then raise exception 'Member not found.'; end if;
  end if;
  v_self := v_target=(select auth.uid());
  return query
  with definitions(achievement_key,title,description,badge_icon,target_value) as (
    values
    ('first_harvest','First Harvest','Sell your first crop successfully.','🌱',1::bigint),
    ('ten_harvests','Active Farmer','Complete 10 successful harvest sales.','🧺',10::bigint),
    ('level_100','Farming Expert','Reach Farm Level 100.','🌿',100::bigint),
    ('level_500','Master Farmer','Reach Farm Level 500.','🏅',500::bigint),
    ('watermelon_harvest','Watermelon King','Successfully harvest Watermelon.','🍉',1::bigint),
    ('millionaire_farmer','Millionaire Farmer','Earn 1,000,000 Lifetime Farm Points.','💰',1000000::bigint),
    ('level_1000','Legendary Farmer','Reach Farm Level 1,000.','👑',1000::bigint)
  ),
  stats as (
    select f.user_id,f.level,f.lifetime_fp,
      (select count(*) from app_private.yarnhub_farm_harvest_sales s where s.user_id=f.user_id)::bigint as sales,
      exists(select 1 from app_private.yarnhub_farm_harvest_sales s where s.user_id=f.user_id and s.crop_key='watermelon') as watermelon
    from public.yarnhub_farms f where f.user_id=v_target
  )
  select d.achievement_key,d.title,d.description,d.badge_icon,
    (a.achievement_key is not null),a.earned_at,
    case d.achievement_key
      when 'first_harvest' then coalesce(st.sales,0)
      when 'ten_harvests' then coalesce(st.sales,0)
      when 'level_100' then coalesce(st.level,0)::bigint
      when 'level_500' then coalesce(st.level,0)::bigint
      when 'level_1000' then coalesce(st.level,0)::bigint
      when 'millionaire_farmer' then coalesce(st.lifetime_fp,0)
      when 'watermelon_harvest' then case when coalesce(st.watermelon,false) then 1 else 0 end
      else 0
    end::bigint,d.target_value
  from definitions d
  left join stats st on true
  left join app_private.yarnhub_farm_achievements a on a.user_id=v_target and a.achievement_key=d.achievement_key
  where v_self or a.achievement_key is not null
  order by case when a.achievement_key is not null then 0 else 1 end,d.achievement_key;
end;
$function$;
revoke all on function public.yarnhub_get_farm_achievements(text) from public,anon;
grant execute on function public.yarnhub_get_farm_achievements(text) to authenticated;
