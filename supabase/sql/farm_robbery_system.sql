-- YarnHub Farm Robbery System
-- A successful robbery takes one fully grown, harvest-ready crop from another member.
-- The robber receives the crop's normal FP value. No Member of the Day sale points are awarded.
-- Animals, animal products, seeds and pre-existing FP balances are not affected.

create table if not exists app_private.yarnhub_farm_robberies (
 id bigint generated always as identity primary key,
 robber_user_id uuid not null references auth.users(id) on delete cascade,
 victim_user_id uuid not null references auth.users(id) on delete cascade,
 farm_id uuid not null references public.yarnhub_farms(id) on delete cascade,
 plot_id uuid not null references public.yarnhub_farm_plots(id) on delete cascade,
 crop_key text not null,
 crop_planted_at timestamptz not null,
 farm_points_stolen bigint not null check(farm_points_stolen>0),
 stolen_at timestamptz not null default clock_timestamp(),
 constraint yarnhub_farm_robberies_not_self check(robber_user_id<>victim_user_id),
 constraint yarnhub_farm_robberies_one_per_crop unique(plot_id,crop_planted_at)
);
create index if not exists yarnhub_farm_robberies_robber_time_idx on app_private.yarnhub_farm_robberies(robber_user_id,stolen_at desc);
create index if not exists yarnhub_farm_robberies_victim_time_idx on app_private.yarnhub_farm_robberies(victim_user_id,stolen_at desc);
alter table app_private.yarnhub_farm_robberies enable row level security;
revoke all on app_private.yarnhub_farm_robberies from anon,authenticated;

create or replace function public.yarnhub_get_robbery_targets()
returns jsonb language plpgsql volatile security definer set search_path=''
as $$
declare v_uid uuid := (select auth.uid());
begin
 if v_uid is null then raise exception 'Sign in to visit Farm Robbery.'; end if;
 return jsonb_build_object(
  'targets',coalesce((
   select jsonb_agg(jsonb_build_object('plot_id',x.plot_id,'farm_name',x.farm_name,'owner_name',x.owner_name,'username',x.username,'crop_key',x.crop_key,'reward_fp',x.reward_fp,'harvest_ready_at',x.harvest_ready_at) order by x.harvest_ready_at)
   from (
    select p.id as plot_id,f.farm_name,coalesce(nullif(pr.display_name,''),pr.username) as owner_name,pr.username,p.crop_key,
     case p.crop_key when 'chili' then 10000 when 'beet' then 1000 when 'pumpkin' then 1500 when 'pineapple' then 2000 when 'apple' then 4000 when 'orange' then 8000 when 'grapes' then 15000 when 'strawberry' then 30000 when 'watermelon' then 40000 else 0 end as reward_fp,
     coalesce(p.harvest_ready_at,p.growth_completed_at+
      (case p.crop_key when 'chili' then interval '1 hour' when 'beet' then interval '2 hours' when 'pumpkin' then interval '3 hours' when 'pineapple' then interval '4 hours' when 'apple' then interval '5 hours' when 'orange' then interval '6 hours' when 'grapes' then interval '8 hours' when 'strawberry' then interval '10 hours' when 'watermelon' then interval '12 hours' else interval '100 years' end)*
      ((100-p.telegram_reduction_percent)::numeric/100)::double precision) as harvest_ready_at
    from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id join public.profiles pr on pr.id=f.user_id
    where f.user_id<>v_uid and p.crop_key is not null and p.planted_at is not null and p.growth_progress>=100 and p.growth_completed_at is not null
     and coalesce(p.harvest_ready_at,p.growth_completed_at+
      (case p.crop_key when 'chili' then interval '1 hour' when 'beet' then interval '2 hours' when 'pumpkin' then interval '3 hours' when 'pineapple' then interval '4 hours' when 'apple' then interval '5 hours' when 'orange' then interval '6 hours' when 'grapes' then interval '8 hours' when 'strawberry' then interval '10 hours' when 'watermelon' then interval '12 hours' else interval '100 years' end)*
      ((100-p.telegram_reduction_percent)::numeric/100)::double precision)<=clock_timestamp()
     and not exists(select 1 from app_private.yarnhub_farm_harvest_sales s where s.plot_id=p.id and s.crop_planted_at=p.planted_at)
     and not exists(select 1 from app_private.yarnhub_farm_robberies r where r.plot_id=p.id and r.crop_planted_at=p.planted_at)
   ) x
  ),'[]'::jsonb),
  'next_robbery_at',(select max(stolen_at)+interval '24 hours' from app_private.yarnhub_farm_robberies where robber_user_id=v_uid),
  'history',coalesce((
   select jsonb_agg(jsonb_build_object('id',z.id,'direction',z.direction,'other_member',z.other_member,'farm_name',z.farm_name,'crop_key',z.crop_key,'reward_fp',z.reward_fp,'stolen_at',z.stolen_at) order by z.stolen_at desc)
   from (
    select r.id,case when r.robber_user_id=v_uid then 'outgoing' else 'incoming' end as direction,
     coalesce(nullif(pr.display_name,''),pr.username) as other_member,f.farm_name,r.crop_key,r.farm_points_stolen as reward_fp,r.stolen_at
    from app_private.yarnhub_farm_robberies r
    join public.yarnhub_farms f on f.id=r.farm_id
    join public.profiles pr on pr.id=case when r.robber_user_id=v_uid then r.victim_user_id else r.robber_user_id end
    where r.robber_user_id=v_uid or r.victim_user_id=v_uid order by r.stolen_at desc limit 20
   ) z
  ),'[]'::jsonb)
 );
end $$;

create or replace function public.yarnhub_steal_farm_harvest(p_plot_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare
 v_uid uuid := (select auth.uid()); v_plot public.yarnhub_farm_plots%rowtype;
 v_own_farm public.yarnhub_farms%rowtype; v_victim_farm public.yarnhub_farms%rowtype;
 v_reward bigint; v_ready timestamptz; v_now timestamptz := clock_timestamp();
begin
 if v_uid is null then raise exception 'Sign in to attempt a robbery.'; end if;
 select * into v_own_farm from public.yarnhub_farms where user_id=v_uid for update;
 if not found then raise exception 'Create your own farm before attempting a robbery.'; end if;
 if exists(select 1 from app_private.yarnhub_farm_robberies where robber_user_id=v_uid and stolen_at>v_now-interval '24 hours') then
  raise exception 'You can successfully rob one harvest every 24 hours. Try again later.';
 end if;
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id<>v_uid for update of p;
 if not found then raise exception 'That harvest is unavailable or belongs to your farm.'; end if;
 select f.* into v_victim_farm from public.yarnhub_farms f where f.id=v_plot.farm_id;
 if v_plot.crop_key is null or v_plot.planted_at is null or v_plot.growth_progress<100 or v_plot.growth_completed_at is null then raise exception 'Only fully grown, harvest-ready crops can be stolen.'; end if;
 v_ready:=coalesce(v_plot.harvest_ready_at,v_plot.growth_completed_at+
  (case v_plot.crop_key when 'chili' then interval '1 hour' when 'beet' then interval '2 hours' when 'pumpkin' then interval '3 hours' when 'pineapple' then interval '4 hours' when 'apple' then interval '5 hours' when 'orange' then interval '6 hours' when 'grapes' then interval '8 hours' when 'strawberry' then interval '10 hours' when 'watermelon' then interval '12 hours' else interval '100 years' end)*
  ((100-v_plot.telegram_reduction_percent)::numeric/100)::double precision);
 if v_ready>v_now then raise exception 'That crop is not ready for harvest yet.'; end if;
 if exists(select 1 from app_private.yarnhub_farm_harvest_sales s where s.plot_id=v_plot.id and s.crop_planted_at=v_plot.planted_at) then raise exception 'That crop has already been sold.'; end if;
 if exists(select 1 from app_private.yarnhub_farm_robberies r where r.plot_id=v_plot.id and r.crop_planted_at=v_plot.planted_at) then raise exception 'That harvest has already been stolen.'; end if;
 v_reward:=case v_plot.crop_key when 'chili' then 10000 when 'beet' then 1000 when 'pumpkin' then 1500 when 'pineapple' then 2000 when 'apple' then 4000 when 'orange' then 8000 when 'grapes' then 15000 when 'strawberry' then 30000 when 'watermelon' then 40000 else null end;
 if v_reward is null then raise exception 'This crop cannot be stolen.'; end if;
 insert into app_private.yarnhub_farm_robberies(robber_user_id,victim_user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_stolen)
 values(v_uid,v_victim_farm.user_id,v_victim_farm.id,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_reward);
 update public.yarnhub_farms set available_fp=available_fp+v_reward,lifetime_fp=lifetime_fp+v_reward,updated_at=v_now where id=v_own_farm.id;
 update public.yarnhub_farm_plots set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,
  growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,telegram_reduction_percent=0
 where id=v_plot.id;
 return jsonb_build_object('success',true,'crop_key',v_plot.crop_key,'farm_points_stolen',v_reward,
  'message','You stole the '||v_plot.crop_key||' harvest and earned '||v_reward||' FP. The owner has lost that harvest.');
end $$;

revoke all on function public.yarnhub_get_robbery_targets() from public,anon;
revoke all on function public.yarnhub_steal_farm_harvest(uuid) from public,anon;
grant execute on function public.yarnhub_get_robbery_targets() to authenticated;
grant execute on function public.yarnhub_steal_farm_harvest(uuid) to authenticated;

-- Allow a plot to be cleared only after a matching successful sale OR robbery ledger entry.
create or replace function private.yarnhub_validate_farm_planting()
returns trigger language plpgsql security definer set search_path=''
as $$
declare farm_level integer; required_level integer; duration_seconds integer; planted_time timestamptz; chili_claimed_farm_id uuid;
begin
 if old.plot_status<>'empty' then
  if new.crop_key is null and new.plot_status='empty' and (
   exists(select 1 from app_private.yarnhub_farm_harvest_sales s where s.plot_id=old.id and s.crop_planted_at=old.planted_at)
   or exists(select 1 from app_private.yarnhub_farm_robberies r where r.plot_id=old.id and r.crop_planted_at=old.planted_at)
  ) then return new; end if;
  if new.crop_key is distinct from old.crop_key or new.planted_at is distinct from old.planted_at
     or new.growth_seconds is distinct from old.growth_seconds or new.ready_at is distinct from old.ready_at then
   raise exception 'A planted crop cannot be replaced or have its planting record changed.';
  end if;
  if new.plot_status not in (old.plot_status,'mature','growing') then raise exception 'This crop cannot return to an earlier planting state.'; end if;
  return new;
 end if;
 if new.plot_status<>'planted' or old.crop_key is not null or old.planted_at is not null
    or old.growth_seconds is not null or old.ready_at is not null then raise exception 'This plot is not empty and cannot be planted in that way.'; end if;
 required_level:=case new.crop_key when 'chili' then 1 when 'beet' then 3 when 'pumpkin' then 15 when 'pineapple' then 30 when 'apple' then 60 when 'orange' then 100 when 'grapes' then 200 when 'strawberry' then 500 when 'watermelon' then 1000 else null end;
 duration_seconds:=case new.crop_key when 'chili' then 14400 when 'beet' then 28800 when 'pumpkin' then 43200 when 'pineapple' then 86400 when 'apple' then 129600 when 'orange' then 172800 when 'grapes' then 259200 when 'strawberry' then 345600 when 'watermelon' then 432000 else null end;
 if required_level is null or duration_seconds is null then raise exception 'Unknown crop selected.'; end if;
 select f.level into farm_level from public.yarnhub_farms f where f.id=new.farm_id and f.user_id=(select auth.uid());
 if farm_level is null then raise exception 'Farm not found or access denied.'; end if;
 if farm_level<required_level then raise exception 'This crop is locked until farm level %.',required_level; end if;
 if new.crop_key='chili' then
  update public.yarnhub_farms set chili_welcome_claimed=true,updated_at=pg_catalog.clock_timestamp()
  where id=new.farm_id and user_id=(select auth.uid()) and chili_welcome_claimed=false returning id into chili_claimed_farm_id;
  if chili_claimed_farm_id is null then raise exception 'Chili is a one-time welcome crop and has already been used on this farm.'; end if;
 end if;
 planted_time:=pg_catalog.clock_timestamp(); new.planted_at:=planted_time; new.growth_seconds:=duration_seconds; new.ready_at:=planted_time+duration_seconds*interval '1 second';
 new.growth_progress:=0; new.growth_completed_at:=null; new.harvest_ready_at:=null; new.harvested_at:=null; new.telegram_reduction_percent:=0;
 return new;
end;
$$;
