alter table public.yarnhub_farm_plots
  add column crop_key text,
  add column planted_at timestamptz;

create policy "Members can plant their own farm plots"
on public.yarnhub_farm_plots
for update to authenticated
using (exists (
  select 1 from public.yarnhub_farms f
  where f.id = yarnhub_farm_plots.farm_id
    and f.user_id = (select auth.uid())
))
with check (exists (
  select 1 from public.yarnhub_farms f
  where f.id = yarnhub_farm_plots.farm_id
    and f.user_id = (select auth.uid())
));

grant update (plot_status, crop_key, planted_at)
on public.yarnhub_farm_plots to authenticated;

create or replace function private.yarnhub_validate_farm_planting()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  farm_level integer;
  required_level integer;
begin
  if old.plot_status <> 'empty'
     or new.plot_status <> 'planted'
     or old.crop_key is not null
     or old.planted_at is not null then
    raise exception 'This plot is not empty and cannot be planted again yet.';
  end if;
  required_level := case new.crop_key
    when 'chili' then 1 when 'beet' then 5 when 'pumpkin' then 15
    when 'pineapple' then 30 when 'apple' then 60 when 'orange' then 100
    when 'grapes' then 200 when 'strawberry' then 500 when 'watermelon' then 1000
    else null end;
  if required_level is null then raise exception 'Unknown crop selected.'; end if;
  select f.level into farm_level from public.yarnhub_farms f
  where f.id = new.farm_id and f.user_id = (select auth.uid());
  if farm_level is null then raise exception 'Farm not found or access denied.'; end if;
  if farm_level < required_level then raise exception 'This crop is locked until farm level %.', required_level; end if;
  new.planted_at := pg_catalog.now();
  return new;
end;
$$;
revoke all on function private.yarnhub_validate_farm_planting() from public, anon, authenticated;
create trigger yarnhub_validate_farm_planting
before update on public.yarnhub_farm_plots
for each row execute function private.yarnhub_validate_farm_planting();

create or replace function public.yarnhub_plant_crop(p_plot_id uuid, p_crop_key text)
returns public.yarnhub_farm_plots
language plpgsql
security invoker
set search_path = ''
as $$
declare planted_plot public.yarnhub_farm_plots;
begin
  update public.yarnhub_farm_plots p
  set crop_key = lower(pg_catalog.btrim(p_crop_key)), plot_status = 'planted'
  where p.id = p_plot_id and p.plot_status = 'empty'
    and p.crop_key is null and p.planted_at is null
    and exists (select 1 from public.yarnhub_farms f
      where f.id = p.farm_id and f.user_id = (select auth.uid()))
  returning p.* into planted_plot;
  if planted_plot.id is null then
    raise exception 'This plot is unavailable, already planted, or does not belong to you.';
  end if;
  return planted_plot;
end;
$$;
revoke all on function public.yarnhub_plant_crop(uuid, text) from public, anon;
grant execute on function public.yarnhub_plant_crop(uuid, text) to authenticated;
