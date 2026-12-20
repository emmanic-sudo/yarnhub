-- YarnHub Farm Stage 2: permanent crop access and one active crop
-- Applied to Supabase project ylikssojlqsbgrglcrdr.
-- Free planting: no FP is charged to plant or grow a crop.
-- Existing planted crops are not changed or deleted.

create or replace function private.yarnhub_validate_farm_planting()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_crop public.yarnhub_farm_crop_catalog%rowtype;
  v_user uuid := (select auth.uid());
  v_now timestamptz := pg_catalog.clock_timestamp();
begin
  if old.plot_status <> 'empty' then
    if new.crop_key is null and new.plot_status = 'empty' and (
      exists (select 1 from app_private.yarnhub_farm_harvest_sales s
        where s.plot_id = old.id and s.crop_planted_at = old.planted_at)
      or exists (select 1 from app_private.yarnhub_farm_robberies r
        where r.plot_id = old.id and r.crop_planted_at = old.planted_at)
    ) then return new; end if;

    if new.crop_key is distinct from old.crop_key
       or new.planted_at is distinct from old.planted_at
       or new.growth_seconds is distinct from old.growth_seconds
       or new.ready_at is distinct from old.ready_at then
      raise exception 'A planted crop cannot be replaced or have its planting record changed.';
    end if;
    if new.plot_status not in (old.plot_status, 'mature', 'growing') then
      raise exception 'This crop cannot return to an earlier planting state.';
    end if;
    return new;
  end if;

  if new.plot_status <> 'planted' or old.crop_key is not null
     or old.planted_at is not null or old.growth_seconds is not null or old.ready_at is not null then
    raise exception 'This plot is not empty and cannot be planted in that way.';
  end if;

  if v_user is null or not exists (
    select 1 from public.yarnhub_farms f where f.id = new.farm_id and f.user_id = v_user
  ) then raise exception 'Farm not found or access denied.'; end if;

  select c.* into v_crop from public.yarnhub_farm_crop_catalog c
  where c.crop_key = pg_catalog.lower(pg_catalog.btrim(coalesce(new.crop_key, '')))
    and c.active = true;
  if not found then raise exception 'Unknown or unavailable crop selected.'; end if;

  if not exists (
    select 1 from app_private.yarnhub_farm_crop_unlocks u
    where u.farm_id = new.farm_id and u.user_id = v_user and u.crop_key = v_crop.crop_key
  ) then raise exception 'This crop has not been permanently unlocked on your farm.'; end if;

  if exists (
    select 1 from public.yarnhub_farm_plots p
    where p.farm_id = new.farm_id and p.id <> old.id
      and p.crop_key is not null and p.plot_status in ('planted', 'growing', 'mature')
  ) then raise exception 'You can grow only one crop at a time. Finish your current crop first.'; end if;

  new.crop_key := v_crop.crop_key;
  new.planted_at := v_now;
  new.growth_seconds := v_crop.growth_seconds;
  new.ready_at := v_now + v_crop.growth_seconds * interval '1 second';
  new.growth_progress := 0;
  new.growth_completed_at := null;
  new.harvest_ready_at := null;
  new.harvested_at := null;
  new.telegram_reduction_percent := 0;
  return new;
end;
$function$;

create or replace function public.yarnhub_plant_crop(p_plot_id uuid, p_crop_key text)
returns public.yarnhub_farm_plots
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_plot public.yarnhub_farm_plots%rowtype;
  v_farm_id uuid;
  v_key text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_crop_key, '')));
begin
  select f.id into v_farm_id from public.yarnhub_farms f
  where f.user_id = (select auth.uid());
  if v_farm_id is null then raise exception 'Create your farm before planting a crop.'; end if;

  if not exists (
    select 1 from app_private.yarnhub_farm_crop_unlocks u
    where u.farm_id = v_farm_id and u.user_id = (select auth.uid()) and u.crop_key = v_key
  ) then raise exception 'This crop is locked. Previously unlocked crops remain available permanently.'; end if;

  update public.yarnhub_farm_plots p
  set crop_key = v_key, plot_status = 'planted'
  where p.id = p_plot_id and p.farm_id = v_farm_id
    and p.plot_status = 'empty' and p.crop_key is null and p.planted_at is null
  returning p.* into v_plot;

  if v_plot.id is null then raise exception 'This plot is unavailable or does not belong to your farm.'; end if;
  return v_plot;
end;
$function$;

revoke all on function public.yarnhub_plant_crop(uuid, text) from public, anon;
grant execute on function public.yarnhub_plant_crop(uuid, text) to authenticated;
comment on function public.yarnhub_plant_crop(uuid, text) is
'Plants a permanently unlocked crop for free. A member may have only one active growing crop at a time.';
