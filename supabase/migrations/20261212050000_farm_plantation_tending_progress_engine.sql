create table if not exists public.yarnhub_farm_plot_actions (
 id uuid primary key default gen_random_uuid(),
 plot_id uuid not null references public.yarnhub_farm_plots(id) on delete cascade,
 action_type text not null check(action_type in ('water','fertilizer','boost')),
 started_at timestamptz not null default now(),
 completes_at timestamptz not null,
 completed_at timestamptz,
 fp_cost bigint not null default 0 check(fp_cost>=0),
 created_at timestamptz not null default now()
);
create unique index if not exists yarnhub_one_pending_action_per_type on public.yarnhub_farm_plot_actions(plot_id,action_type) where completed_at is null;
create index if not exists yarnhub_farm_plot_actions_due_idx on public.yarnhub_farm_plot_actions(plot_id,completes_at) where completed_at is null;
alter table public.yarnhub_farm_plot_actions enable row level security;
create policy "Members can view actions on their own farm plots" on public.yarnhub_farm_plot_actions for select to authenticated using (exists(select 1 from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id where p.id=plot_id and f.user_id=(select auth.uid())));
revoke all on public.yarnhub_farm_plot_actions from anon,authenticated;
grant select on public.yarnhub_farm_plot_actions to authenticated;
alter table public.yarnhub_farm_plots add column if not exists growth_progress numeric(5,2) not null default 0, add column if not exists growth_completed_at timestamptz, add column if not exists harvest_ready_at timestamptz;
alter table public.yarnhub_farm_plots add constraint yarnhub_farm_growth_progress_range check(growth_progress>=0 and growth_progress<=100);
create or replace function public.yarnhub_get_plot_growth(p_plot_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_user uuid:=auth.uid(); v_plot public.yarnhub_farm_plots%rowtype; v_now timestamptz:=pg_catalog.now(); v_gain numeric(5,2); v_actions jsonb;
begin
 if v_user is null then raise exception 'Please sign in to manage your farm.'; end if;
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 select coalesce(sum(case action_type when 'water' then 10 when 'fertilizer' then 10 when 'boost' then 20 else 0 end),0) into v_gain from public.yarnhub_farm_plot_actions where plot_id=p_plot_id and completed_at is null and completes_at<=v_now;
 if v_gain>0 then
  update public.yarnhub_farm_plot_actions set completed_at=v_now where plot_id=p_plot_id and completed_at is null and completes_at<=v_now;
  update public.yarnhub_farm_plots set growth_progress=least(100,growth_progress+v_gain),growth_completed_at=case when least(100,growth_progress+v_gain)>=100 then coalesce(growth_completed_at,v_now) else growth_completed_at end,plot_status=case when least(100,growth_progress+v_gain)>=100 then 'mature' else plot_status end where id=p_plot_id returning * into v_plot;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object('action_type',a.action_type,'started_at',a.started_at,'completes_at',a.completes_at,'seconds_left',greatest(0,ceil(extract(epoch from(a.completes_at-v_now)))::integer) order by a.action_type),'[]'::jsonb) into v_actions from public.yarnhub_farm_plot_actions a where a.plot_id=p_plot_id and a.completed_at is null;
 return jsonb_build_object('plot_id',v_plot.id,'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,'plot_status',v_plot.plot_status,'growth_progress',v_plot.growth_progress,'growth_completed_at',v_plot.growth_completed_at,'harvest_ready_at',v_plot.harvest_ready_at,'actions',v_actions);
end; $$;
create or replace function public.yarnhub_start_plot_action(p_plot_id uuid,p_action_type text) returns jsonb language plpgsql security definer set search_path='' as $$
declare v_user uuid:=auth.uid(); v_plot public.yarnhub_farm_plots%rowtype; v_cost bigint:=0; v_duration interval;
begin
 if v_user is null then raise exception 'Please sign in to manage your farm.'; end if;
 if p_action_type not in ('water','fertilizer','boost') then raise exception 'Unknown farm action.'; end if;
 perform public.yarnhub_get_plot_growth(p_plot_id);
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 if v_plot.crop_key is null or v_plot.plot_status='empty' then raise exception 'Plant a crop before tending this plot.'; end if;
 if v_plot.growth_progress>=100 then raise exception 'This crop has completed its growth stage.'; end if;
 if p_action_type='water' then v_duration:=interval '5 minutes';
 elsif p_action_type='fertilizer' then v_duration:=interval '10 minutes';
 else
  if v_plot.crop_key<>'chili' then raise exception 'The boost price for this crop has not been set yet.'; end if;
  v_duration:=interval '20 minutes';v_cost:=100;
  update public.yarnhub_farms set available_fp=available_fp-v_cost,updated_at=pg_catalog.now() where user_id=v_user and available_fp>=v_cost;
  if not found then raise exception 'You need 100 FP to boost this Chili crop.'; end if;
 end if;
 insert into public.yarnhub_farm_plot_actions(plot_id,action_type,started_at,completes_at,fp_cost) values(p_plot_id,p_action_type,pg_catalog.now(),pg_catalog.now()+v_duration,v_cost);
 return public.yarnhub_get_plot_growth(p_plot_id);
exception when unique_violation then raise exception 'This action is already running. Wait for its countdown to finish.';
end; $$;
revoke all on function public.yarnhub_get_plot_growth(uuid) from public,anon;
revoke all on function public.yarnhub_start_plot_action(uuid,text) from public,anon;
grant execute on function public.yarnhub_get_plot_growth(uuid) to authenticated;
grant execute on function public.yarnhub_start_plot_action(uuid,text) to authenticated;
