-- YarnHub Farm Stage 2a: secure permanent-unlock lookup in the planting RPC.
-- The unlock ledger is private, so the RPC performs an explicit auth.uid() ownership check
-- while running with its owner's database privileges.

create or replace function public.yarnhub_plant_crop(p_plot_id uuid, p_crop_key text)
returns public.yarnhub_farm_plots
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_plot public.yarnhub_farm_plots%rowtype;
  v_user uuid := (select auth.uid());
  v_farm_id uuid;
  v_key text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_crop_key, '')));
begin
  if v_user is null then
    raise exception 'Please sign in before planting a crop.';
  end if;

  select f.id into v_farm_id
  from public.yarnhub_farms f
  where f.user_id = v_user
  for update;

  if v_farm_id is null then
    raise exception 'Create your farm before planting a crop.';
  end if;

  if not exists (
    select 1 from app_private.yarnhub_farm_crop_unlocks u
    where u.farm_id = v_farm_id and u.user_id = v_user and u.crop_key = v_key
  ) then
    raise exception 'This crop is locked. Previously unlocked crops remain available permanently.';
  end if;

  update public.yarnhub_farm_plots p
  set crop_key = v_key, plot_status = 'planted'
  where p.id = p_plot_id and p.farm_id = v_farm_id
    and p.plot_status = 'empty' and p.crop_key is null and p.planted_at is null
  returning p.* into v_plot;

  if v_plot.id is null then
    raise exception 'This plot is unavailable or does not belong to your farm.';
  end if;

  return v_plot;
end;
$function$;

revoke all on function public.yarnhub_plant_crop(uuid, text) from public, anon;
grant execute on function public.yarnhub_plant_crop(uuid, text) to authenticated;
