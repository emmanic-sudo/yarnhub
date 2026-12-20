CREATE OR REPLACE FUNCTION public.yarnhub_harvest_crop(p_plot_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_plot public.yarnhub_farm_plots%rowtype;
  v_farm public.yarnhub_farms%rowtype;
  v_reward bigint;
  v_inventory_id uuid;
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_sell_at timestamptz;
begin
  if v_user is null then raise exception 'Please sign in to harvest.'; end if;
  perform public.yarnhub_get_plot_growth(p_plot_id);
  select p.* into v_plot from public.yarnhub_farm_plots p
  join public.yarnhub_farms f on f.id=p.farm_id
  where p.id=p_plot_id and f.user_id=v_user for update of p;
  if not found then raise exception 'Farm plot not found or access denied.'; end if;
  if v_plot.crop_key is null or v_plot.planted_at is null then raise exception 'There is no crop to harvest in this field.'; end if;
  if v_plot.growth_progress < 100 or v_plot.growth_completed_at is null then raise exception 'Your crop must reach 100%% growth before harvesting.'; end if;
  if v_plot.harvest_ready_at is null or v_plot.harvest_ready_at > v_now then raise exception 'Your crop is still in its harvest waiting period.'; end if;
  select c.harvest_reward_fp into v_reward from public.yarnhub_farm_crop_catalog c
  where c.crop_key=v_plot.crop_key and c.active=true;
  if v_reward is null or v_reward <= 0 then raise exception 'Farm Point reward for this crop is not configured.'; end if;
  select f.* into v_farm from public.yarnhub_farms f where f.id=v_plot.farm_id and f.user_id=v_user for update;
  if not found then raise exception 'Your farm could not be found.'; end if;
  v_sell_at := v_now + interval '4 hours';
  insert into app_private.yarnhub_farm_harvest_inventory
    (farm_id,user_id,source_plot_id,crop_key,crop_planted_at,harvested_at,sell_available_at,reward_fp)
  values (v_farm.id,v_user,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_now,v_sell_at,v_reward)
  on conflict (source_plot_id,crop_planted_at) do nothing returning id into v_inventory_id;
  if v_inventory_id is null then raise exception 'This crop has already been harvested.'; end if;
  update public.yarnhub_farm_plots
  set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,
      growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,
      telegram_reduction_percent=0
  where id=v_plot.id;
  return pg_catalog.jsonb_build_object('success',true,'inventory_id',v_inventory_id,
    'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,'farm_points_to_award',v_reward,
    'harvested_at',v_now,'sell_available_at',v_sell_at,
    'message','Harvest stored. Your field is free to plant again; this crop can be sold after four hours.');
end;
$function$


CREATE OR REPLACE FUNCTION public.yarnhub_get_harvest_inventory()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid(); v_items jsonb;
begin
  if v_user is null then raise exception 'Please sign in to view your farm inventory.'; end if;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'id',i.id,'crop_key',i.crop_key,'reward_fp',i.reward_fp,'harvested_at',i.harvested_at,
    'sell_available_at',i.sell_available_at,'sold_at',i.sold_at,
    'seconds_until_sale',greatest(0,ceil(extract(epoch from (i.sell_available_at-pg_catalog.clock_timestamp())))::integer)
  ) order by i.created_at desc),'[]'::jsonb)
  into v_items from app_private.yarnhub_farm_harvest_inventory i where i.user_id=v_user;
  return pg_catalog.jsonb_build_object('items',v_items);
end;
$function$


CREATE OR REPLACE FUNCTION public.yarnhub_sell_harvested_crop(p_inventory_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_item app_private.yarnhub_farm_harvest_inventory%rowtype;
  v_farm public.yarnhub_farms%rowtype;
  v_sale_id bigint;
  v_plot_id uuid;
  v_now timestamptz := pg_catalog.clock_timestamp();
begin
  if v_user is null then raise exception 'Please sign in to sell your crop.'; end if;
  select i.* into v_item from app_private.yarnhub_farm_harvest_inventory i
  where i.id=p_inventory_id and i.user_id=v_user for update;
  if not found then raise exception 'Harvested crop not found.'; end if;
  if v_item.sold_at is not null then raise exception 'This crop has already been sold.'; end if;
  if v_item.sell_available_at > v_now then
    raise exception 'This crop can be sold in % seconds.',greatest(1,ceil(extract(epoch from (v_item.sell_available_at-v_now)))::integer);
  end if;
  select f.* into v_farm from public.yarnhub_farms f
  where f.id=v_item.farm_id and f.user_id=v_user for update;
  if not found then raise exception 'Your farm could not be found.'; end if;
  v_plot_id:=coalesce(v_item.source_plot_id,(select p.id from public.yarnhub_farm_plots p where p.farm_id=v_item.farm_id order by p.plot_number limit 1));
  if v_plot_id is null then raise exception 'A farm field is required to complete this sale.'; end if;
  update app_private.yarnhub_farm_harvest_inventory set sold_at=v_now
  where id=v_item.id and sold_at is null;
  if not found then raise exception 'This crop has already been sold.'; end if;
  insert into app_private.yarnhub_farm_harvest_sales
    (user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_awarded,member_day_points_awarded,sold_at)
  values (v_user,v_item.farm_id,v_plot_id,v_item.crop_key,v_item.crop_planted_at,v_item.reward_fp,5,v_now)
  on conflict (plot_id,crop_planted_at) do nothing returning id into v_sale_id;
  if v_sale_id is null then raise exception 'A sale record already exists for this harvest.'; end if;
  update public.yarnhub_farms set available_fp=available_fp+v_item.reward_fp,updated_at=v_now where id=v_farm.id;
  insert into app_private.yarnhub_member_day_points(competition_date,user_id,farm_sale_points)
  values ((v_now at time zone 'Africa/Lagos')::date,v_user,5)
  on conflict (competition_date,user_id) do update
  set farm_sale_points=app_private.yarnhub_member_day_points.farm_sale_points+5,updated_at=v_now;
  return pg_catalog.jsonb_build_object('success',true,'sale_id',v_sale_id,'inventory_id',v_item.id,
    'crop_key',v_item.crop_key,'farm_points_awarded',v_item.reward_fp,'member_day_points_awarded',5,
    'available_fp',v_farm.available_fp+v_item.reward_fp,'level',v_farm.level,'sold_at',v_now);
end;
$function$


REVOKE ALL ON FUNCTION public.yarnhub_harvest_crop(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_harvest_crop(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.yarnhub_get_harvest_inventory() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_harvest_inventory() TO authenticated;
REVOKE ALL ON FUNCTION public.yarnhub_sell_harvested_crop(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_sell_harvested_crop(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.yarnhub_harvest_and_sell(uuid) FROM PUBLIC, anon, authenticated;