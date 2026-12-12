
-- YarnHub Community Farm: harvest, sell, and Member of the Day integration.
alter table public.yarnhub_farm_plots add column if not exists harvested_at timestamptz;
alter table app_private.yarnhub_member_day_points add column if not exists farm_sale_points integer not null default 0;

create table if not exists app_private.yarnhub_farm_harvest_sales (
 id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 farm_id uuid not null references public.yarnhub_farms(id) on delete cascade,
 plot_id uuid not null references public.yarnhub_farm_plots(id) on delete cascade,
 crop_key text not null,
 crop_planted_at timestamptz not null,
 farm_points_awarded bigint not null check(farm_points_awarded>0),
 member_day_points_awarded integer not null default 5 check(member_day_points_awarded=5),
 sold_at timestamptz not null default pg_catalog.clock_timestamp(),
 constraint yarnhub_farm_harvest_sales_crop_once unique(plot_id,crop_planted_at)
);
revoke all on app_private.yarnhub_farm_harvest_sales from public,anon,authenticated;
revoke all on sequence app_private.yarnhub_farm_harvest_sales_id_seq from public,anon,authenticated;

alter table public.yarnhub_farms
 add column if not exists chili_welcome_claimed boolean not null default false;

create or replace function private.yarnhub_validate_farm_planting()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare farm_level integer; required_level integer; duration_seconds integer; planted_time timestamptz; chili_claimed_farm_id uuid;
begin
 if old.plot_status<>'empty' then
  if new.crop_key is null and new.plot_status='empty' and exists(
   select 1 from app_private.yarnhub_farm_harvest_sales s where s.plot_id=old.id and s.crop_planted_at=old.planted_at
  ) then return new; end if;
  if new.crop_key is distinct from old.crop_key or new.planted_at is distinct from old.planted_at
     or new.growth_seconds is distinct from old.growth_seconds or new.ready_at is distinct from old.ready_at then
   raise exception 'A planted crop cannot be replaced or have its planting record changed.';
  end if;
  if new.plot_status not in (old.plot_status,'mature','growing') then raise exception 'This crop cannot return to an earlier planting state.'; end if;
  return new;
 end if;
 if new.plot_status<>'planted' or old.crop_key is not null or old.planted_at is not null
    or old.growth_seconds is not null or old.ready_at is not null then
  raise exception 'This plot is not empty and cannot be planted in that way.';
 end if;
 required_level:=case new.crop_key when 'chili' then 1 when 'beet' then 3 when 'pumpkin' then 15 when 'pineapple' then 30
  when 'apple' then 60 when 'orange' then 100 when 'grapes' then 200 when 'strawberry' then 500 when 'watermelon' then 1000 else null end;
 duration_seconds:=case new.crop_key when 'chili' then 14400 when 'beet' then 28800 when 'pumpkin' then 43200 when 'pineapple' then 86400
  when 'apple' then 129600 when 'orange' then 172800 when 'grapes' then 259200 when 'strawberry' then 345600 when 'watermelon' then 432000 else null end;
 if required_level is null or duration_seconds is null then raise exception 'Unknown crop selected.'; end if;
 select f.level into farm_level from public.yarnhub_farms f where f.id=new.farm_id and f.user_id=(select auth.uid());
 if farm_level is null then raise exception 'Farm not found or access denied.'; end if;
 if farm_level<required_level then raise exception 'This crop is locked until farm level %.',required_level; end if;
 if new.crop_key='chili' then
  update public.yarnhub_farms set chili_welcome_claimed=true,updated_at=pg_catalog.clock_timestamp()
  where id=new.farm_id and user_id=(select auth.uid()) and chili_welcome_claimed=false
  returning id into chili_claimed_farm_id;
  if chili_claimed_farm_id is null then
   raise exception 'Chili is a one-time welcome crop and has already been used on this farm.';
  end if;
 end if;
 planted_time:=pg_catalog.clock_timestamp();
 new.planted_at:=planted_time; new.growth_seconds:=duration_seconds; new.ready_at:=planted_time+duration_seconds*interval '1 second';
 new.growth_progress:=0; new.growth_completed_at:=null; new.harvest_ready_at:=null; new.harvested_at:=null; new.telegram_reduction_percent:=0;
 return new;
end;
$function$;

create or replace function public.yarnhub_get_plot_growth(p_plot_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare
 v_user uuid:=auth.uid(); v_plot public.yarnhub_farm_plots%rowtype; v_now timestamptz:=pg_catalog.clock_timestamp();
 v_gain numeric(5,2); v_actions jsonb; v_wait interval; v_expected_ready timestamptz;
begin
 if v_user is null then raise exception 'Please sign in to manage your farm.'; end if;
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 select coalesce(sum(case action_type when 'water' then 10 when 'fertilizer' then 10 when 'boost' then 20 else 0 end),0)
 into v_gain from public.yarnhub_farm_plot_actions where plot_id=p_plot_id and completed_at is null and completes_at<=v_now;
 if v_gain>0 then
  update public.yarnhub_farm_plot_actions set completed_at=v_now where plot_id=p_plot_id and completed_at is null and completes_at<=v_now;
  update public.yarnhub_farm_plots set growth_progress=least(100,growth_progress+v_gain),
   growth_completed_at=case when least(100,growth_progress+v_gain)>=100 then coalesce(growth_completed_at,v_now) else growth_completed_at end,
   plot_status=case when least(100,growth_progress+v_gain)>=100 then 'mature' else plot_status end
  where id=p_plot_id returning * into v_plot;
 end if;
 if v_plot.growth_progress>=100 then
  v_wait:=case v_plot.crop_key when 'chili' then interval '1 hour' when 'beet' then interval '2 hours'
   when 'pumpkin' then interval '3 hours' when 'pineapple' then interval '4 hours' when 'apple' then interval '5 hours'
   when 'orange' then interval '6 hours' when 'grapes' then interval '8 hours' when 'strawberry' then interval '10 hours'
   when 'watermelon' then interval '12 hours' else null end;
  v_expected_ready:=coalesce(v_plot.growth_completed_at,v_now)+v_wait*((100-v_plot.telegram_reduction_percent)::numeric/100)::double precision;
  if v_plot.harvest_ready_at is null or v_expected_ready<v_plot.harvest_ready_at then
   update public.yarnhub_farm_plots set harvest_ready_at=v_expected_ready where id=p_plot_id returning * into v_plot;
  end if;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('action_type',a.action_type,'started_at',a.started_at,'completes_at',a.completes_at,
  'seconds_left',greatest(0,ceil(extract(epoch from(a.completes_at-v_now)))::integer)) order by a.action_type),'[]'::jsonb)
 into v_actions from public.yarnhub_farm_plot_actions a where a.plot_id=p_plot_id and a.completed_at is null;
 return jsonb_build_object('plot_id',v_plot.id,'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,'plot_status',v_plot.plot_status,
  'growth_progress',v_plot.growth_progress,'growth_completed_at',v_plot.growth_completed_at,'harvest_ready_at',v_plot.harvest_ready_at,
  'harvest_seconds_left',case when v_plot.harvest_ready_at is null then null else greatest(0,ceil(extract(epoch from(v_plot.harvest_ready_at-v_now)))::integer) end,
  'harvested_at',v_plot.harvested_at,'actions',v_actions);
end;
$function$;

create or replace function public.yarnhub_harvest_and_sell(p_plot_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid(); v_plot public.yarnhub_farm_plots%rowtype; v_farm public.yarnhub_farms%rowtype;
 v_sale_id bigint; v_reward bigint; v_now timestamptz:=pg_catalog.clock_timestamp();
begin
 if v_user is null then raise exception 'Please sign in to harvest.'; end if;
 perform public.yarnhub_get_plot_growth(p_plot_id);
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 if v_plot.crop_key is null or v_plot.planted_at is null then raise exception 'There is no crop to harvest in this plot.'; end if;
 if v_plot.growth_progress<100 or v_plot.growth_completed_at is null then raise exception 'Your crop must reach 100%% growth before harvesting.'; end if;
 if v_plot.harvest_ready_at is null or v_plot.harvest_ready_at>v_now then raise exception 'Your crop is still in its harvest waiting period.'; end if;
 v_reward:=case v_plot.crop_key when 'chili' then 10000 when 'beet' then 1000 when 'pumpkin' then 1500 when 'pineapple' then 2000
  when 'apple' then 4000 when 'orange' then 8000 when 'grapes' then 15000 when 'strawberry' then 30000
  when 'watermelon' then 40000 else null end;
 if v_reward is null then raise exception 'Farm Point reward for this crop has not been configured yet.'; end if;
 select * into v_farm from public.yarnhub_farms f where f.id=v_plot.farm_id and f.user_id=v_user for update;
 if not found then raise exception 'Your farm could not be found.'; end if;
 insert into app_private.yarnhub_farm_harvest_sales(user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_awarded,member_day_points_awarded,sold_at)
 values(v_user,v_farm.id,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_reward,5,v_now)
 on conflict(plot_id,crop_planted_at) do nothing returning id into v_sale_id;
 if v_sale_id is null then raise exception 'This crop has already been sold.'; end if;
 update public.yarnhub_farms set available_fp=available_fp+v_reward,lifetime_fp=lifetime_fp+v_reward,updated_at=v_now where id=v_farm.id;
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,farm_sale_points)
 values((v_now at time zone 'utc')::date,v_user,5)
 on conflict(competition_date,user_id) do update set farm_sale_points=app_private.yarnhub_member_day_points.farm_sale_points+5,updated_at=v_now;
 update public.yarnhub_farm_plots set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,
  growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,telegram_reduction_percent=0 where id=v_plot.id;
 return jsonb_build_object('success',true,'sale_id',v_sale_id,'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,
  'farm_points_awarded',v_reward,'member_day_points_awarded',5,'available_fp',v_farm.available_fp+v_reward,
  'lifetime_fp',v_farm.lifetime_fp+v_reward,'sold_at',v_now);
end;
$function$;
revoke all on function public.yarnhub_harvest_and_sell(uuid) from public,anon;
grant execute on function public.yarnhub_harvest_and_sell(uuid) to authenticated;

create or replace function public.yarnhub_get_member_day_leaderboard()
returns table(rank bigint,user_id uuid,username text,display_name text,country text,total_points integer,credit_claim_points integer,gold_claim_points integer)
language sql security definer set search_path=''
as $function$
 select row_number() over(order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id) as rank,
  p.user_id,pr.username,pr.display_name,pr.country,(p.total_points+p.farm_sale_points)::integer,p.credit_claim_points,p.gold_claim_points
 from app_private.yarnhub_member_day_points p join public.profiles pr on pr.id=p.user_id
 where p.competition_date=(now() at time zone 'utc')::date and p.user_id<>(select id from public.profiles where username='system_1')
 order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id limit 10;
$function$;

create or replace function public.yarnhub_get_member_day_page(p_page integer default 1)
returns table(rank bigint,user_id uuid,username text,display_name text,country text,total_points integer,total_members bigint,total_pages integer,current_page integer)
language plpgsql security definer set search_path=''
as $function$
declare v_page integer:=greatest(coalesce(p_page,1),1); v_total bigint;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select count(*) into v_total from app_private.yarnhub_member_day_points points
 where points.competition_date=(now() at time zone 'utc')::date and points.user_id<>(select sys_profile.id from public.profiles sys_profile where sys_profile.username='system_1');
 v_page:=least(v_page,greatest(1,ceil(v_total::numeric/10)::integer));
 return query with ranked as(
  select row_number() over(order by(points.total_points+points.farm_sale_points) desc,points.updated_at asc,points.user_id) as row_rank,
   member_profile.id,member_profile.username,member_profile.display_name,member_profile.country,
   (points.total_points+points.farm_sale_points)::integer as combined_points
  from app_private.yarnhub_member_day_points points join public.profiles member_profile on member_profile.id=points.user_id
  where points.competition_date=(now() at time zone 'utc')::date and points.user_id<>(select sys_profile.id from public.profiles sys_profile where sys_profile.username='system_1')
 )
 select ranked.row_rank,ranked.id,ranked.username,ranked.display_name,ranked.country,ranked.combined_points,
  v_total,greatest(1,ceil(v_total::numeric/10)::integer),v_page
 from ranked where ranked.row_rank>(v_page-1)*10 and ranked.row_rank<=v_page*10 order by ranked.row_rank;
end;
$function$;

create or replace function app_private.yarnhub_settle_member_day(p_competition_date date)
returns integer language plpgsql security definer set search_path=''
as $function$
declare r record; awarded integer:=0; inserted_count integer;
begin
 for r in
  select p.user_id,row_number() over(order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id)::integer as place
  from app_private.yarnhub_member_day_points p
  where p.competition_date=p_competition_date and p.user_id<>(select id from public.profiles where username='system_1')
  order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id limit 10
 loop
  insert into app_private.yarnhub_member_day_awards(competition_date,user_id,rank,credits,gold_coins)
  values(p_competition_date,r.user_id,r.place,
   case r.place when 1 then 100000 when 2 then 50000 when 3 then 25000 when 4 then 15000 when 5 then 10000
    when 6 then 7500 when 7 then 5000 when 8 then 3000 when 9 then 2000 else 1000 end,
   case r.place when 1 then 50 when 2 then 20 when 3 then 10 when 4 then 5 when 5 then 3 when 6 then 2 when 7 then 1 else 0 end)
  on conflict do nothing;
  get diagnostics inserted_count=row_count;
  if inserted_count=1 then
   update app_private.yarnhub_bonus_wallets set balance=balance+(select a.credits::integer from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id),
    updated_at=now() where user_id=r.user_id;
   if not found then insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at)
    select r.user_id,a.credits::integer,now()+interval '30 minutes' from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id; end if;
   update app_private.yarnhub_gold_wallets set balance=balance+(select a.gold_coins from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id),
    updated_at=now() where user_id=r.user_id;
   if not found then insert into app_private.yarnhub_gold_wallets(user_id,balance,next_available_at)
    select r.user_id,a.gold_coins,now()+interval '30 minutes' from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id; end if;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
    select r.user_id,'credits',a.credits,'award','Member of the Day','member-day-'||p_competition_date||'-credits'
    from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
    select r.user_id,'gold_coins',a.gold_coins,'award','Member of the Day','member-day-'||p_competition_date||'-gold'
    from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id and a.gold_coins>0;
   awarded:=awarded+1;
  end if;
 end loop;
 return awarded;
end;
$function$;
