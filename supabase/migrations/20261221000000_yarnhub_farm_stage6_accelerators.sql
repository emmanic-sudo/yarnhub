ALTER TABLE app_private.yarnhub_farm_harvest_inventory
  DROP CONSTRAINT IF EXISTS yarnhub_farm_inventory_sell_time_check;
ALTER TABLE app_private.yarnhub_farm_harvest_inventory
  ADD CONSTRAINT yarnhub_farm_inventory_sell_time_check
  CHECK (sell_available_at >= harvested_at);

CREATE OR REPLACE FUNCTION public.yarnhub_apply_crop_boost(p_plot_id uuid, p_boost_type text, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid();
 v_plot public.yarnhub_farm_plots%rowtype;
 v_farm public.yarnhub_farms%rowtype;
 v_cost bigint;
 v_remaining integer;
 v_remove integer;
 v_removed integer;
 v_new_progress numeric(6,2);
 v_now timestamptz:=pg_catalog.clock_timestamp();
begin
 if v_user is null then raise exception 'Please sign in to use a crop accelerator.'; end if;
 if p_idempotency_key is null then raise exception 'A unique boost request key is required.'; end if;
 if p_boost_type is null or p_boost_type not in ('quick','super','instant') then raise exception 'Choose Quick, Super or Instant.'; end if;
 perform public.yarnhub_get_plot_growth(p_plot_id);
 select p.* into v_plot from public.yarnhub_farm_plots p
 join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found or v_plot.crop_key is null then raise exception 'Active crop not found.'; end if;
 if v_plot.growth_seconds is null or v_plot.growth_seconds<=0 then raise exception 'This crop does not have a valid growth timer.'; end if;
 if v_plot.growth_progress>=100 then raise exception 'This crop has already completed its growth stage.'; end if;
 select f.* into v_farm from public.yarnhub_farms f where f.id=v_plot.farm_id and f.user_id=v_user for update;
 if not found then raise exception 'Your farm could not be found.'; end if;

 v_cost:=case v_plot.crop_key
  when 'chili' then case p_boost_type when 'quick' then 100 when 'super' then 300 else 500 end
  when 'beet' then case p_boost_type when 'quick' then 100 when 'super' then 300 else 500 end
  when 'pumpkin' then case p_boost_type when 'quick' then 200 when 'super' then 600 else 1000 end
  when 'pineapple' then case p_boost_type when 'quick' then 200 when 'super' then 600 else 1000 end
  when 'apple' then case p_boost_type when 'quick' then 300 when 'super' then 900 else 1500 end
  when 'orange' then case p_boost_type when 'quick' then 300 when 'super' then 900 else 1500 end
  when 'grapes' then case p_boost_type when 'quick' then 400 when 'super' then 1200 else 2000 end
  when 'strawberry' then case p_boost_type when 'quick' then 400 when 'super' then 1200 else 2000 end
  when 'watermelon' then case p_boost_type when 'quick' then 500 when 'super' then 1500 else 2500 end
  else null end;
 if v_cost is null then raise exception 'Accelerator is not available for this crop.'; end if;
 v_remaining:=greatest(0,ceil(v_plot.growth_seconds::numeric*(100-v_plot.growth_progress)/100)::integer);
 if v_remaining<=0 then raise exception 'This crop has no growth time remaining.'; end if;
 v_remove:=case p_boost_type when 'quick' then 1800 when 'super' then 7200 else v_remaining end;
 v_removed:=least(v_remaining,v_remove);
 v_new_progress:=least(100,v_plot.growth_progress+(v_removed::numeric/v_plot.growth_seconds::numeric*100));
 update public.yarnhub_farms set available_fp=available_fp-v_cost,updated_at=v_now
 where id=v_farm.id and available_fp>=v_cost;
 if not found then raise exception 'You need % FP for this % accelerator.',v_cost,initcap(p_boost_type); end if;
 update public.yarnhub_farm_plots
 set growth_progress=v_new_progress,
     growth_completed_at=case when v_new_progress>=100 then coalesce(growth_completed_at,v_now) else growth_completed_at end,
     plot_status=case when v_new_progress>=100 then 'mature' else plot_status end
 where id=v_plot.id;
 if v_new_progress>=100 then
  update public.yarnhub_farm_plot_actions set completed_at=v_now
  where plot_id=v_plot.id and completed_at is null;
 end if;
 insert into app_private.yarnhub_farm_boost_transactions
 (farm_id,user_id,plot_id,crop_key,boost_type,timer_type,fp_cost,seconds_removed,remaining_seconds_before,idempotency_key)
 values(v_farm.id,v_user,v_plot.id,v_plot.crop_key,p_boost_type,'growth',v_cost,v_removed,v_remaining,p_idempotency_key);
 perform public.yarnhub_get_plot_growth(p_plot_id);
 return pg_catalog.jsonb_build_object('success',true,'boost_type',p_boost_type,'timer_type','growth',
 'fp_cost',v_cost,'seconds_removed',v_removed,'remaining_seconds_before',v_remaining,
 'growth_progress',v_new_progress,'available_fp',v_farm.available_fp-v_cost,'plot_id',p_plot_id);
exception when unique_violation then
 raise exception 'This boost request was already processed. Refresh your crop status.';
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_apply_sale_boost(p_inventory_id uuid, p_boost_type text, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid();
 v_item app_private.yarnhub_farm_harvest_inventory%rowtype;
 v_farm public.yarnhub_farms%rowtype;
 v_cost bigint;
 v_remaining integer;
 v_remove integer;
 v_removed integer;
 v_now timestamptz:=pg_catalog.clock_timestamp();
begin
 if v_user is null then raise exception 'Please sign in to use a sale accelerator.'; end if;
 if p_idempotency_key is null then raise exception 'A unique boost request key is required.'; end if;
 if p_boost_type is null or p_boost_type not in ('quick','super','instant') then raise exception 'Choose Quick, Super or Instant.'; end if;
 select i.* into v_item from app_private.yarnhub_farm_harvest_inventory i
 where i.id=p_inventory_id and i.user_id=v_user for update;
 if not found then raise exception 'Harvested crop not found.'; end if;
 if v_item.sold_at is not null then raise exception 'This crop has already been sold.'; end if;
 v_remaining:=greatest(0,ceil(extract(epoch from(v_item.sell_available_at-v_now)))::integer);
 if v_remaining<=0 then raise exception 'This crop is already ready to sell. No accelerator is needed.'; end if;
 select f.* into v_farm from public.yarnhub_farms f
 where f.id=v_item.farm_id and f.user_id=v_user for update;
 if not found then raise exception 'Your farm could not be found.'; end if;
 v_cost:=case v_item.crop_key
  when 'chili' then case p_boost_type when 'quick' then 100 when 'super' then 300 else 500 end
  when 'beet' then case p_boost_type when 'quick' then 100 when 'super' then 300 else 500 end
  when 'pumpkin' then case p_boost_type when 'quick' then 200 when 'super' then 600 else 1000 end
  when 'pineapple' then case p_boost_type when 'quick' then 200 when 'super' then 600 else 1000 end
  when 'apple' then case p_boost_type when 'quick' then 300 when 'super' then 900 else 1500 end
  when 'orange' then case p_boost_type when 'quick' then 300 when 'super' then 900 else 1500 end
  when 'grapes' then case p_boost_type when 'quick' then 400 when 'super' then 1200 else 2000 end
  when 'strawberry' then case p_boost_type when 'quick' then 400 when 'super' then 1200 else 2000 end
  when 'watermelon' then case p_boost_type when 'quick' then 500 when 'super' then 1500 else 2500 end
  else null end;
 if v_cost is null then raise exception 'Accelerator is not available for this crop.'; end if;
 v_remove:=case p_boost_type when 'quick' then 1800 when 'super' then 7200 else v_remaining end;
 v_removed:=least(v_remaining,v_remove);
 update public.yarnhub_farms set available_fp=available_fp-v_cost,updated_at=v_now
 where id=v_farm.id and available_fp>=v_cost;
 if not found then raise exception 'You need % FP for this % accelerator.',v_cost,initcap(p_boost_type); end if;
 update app_private.yarnhub_farm_harvest_inventory
 set sell_available_at=greatest(v_now,sell_available_at-(v_removed*interval '1 second'))
 where id=v_item.id;
 insert into app_private.yarnhub_farm_boost_transactions
 (farm_id,user_id,plot_id,crop_key,boost_type,timer_type,fp_cost,seconds_removed,remaining_seconds_before,idempotency_key)
 values(v_item.farm_id,v_user,v_item.source_plot_id,v_item.crop_key,p_boost_type,'sale_wait',v_cost,v_removed,v_remaining,p_idempotency_key);
 return pg_catalog.jsonb_build_object('success',true,'boost_type',p_boost_type,'timer_type','sale_wait',
 'fp_cost',v_cost,'seconds_removed',v_removed,'remaining_seconds_before',v_remaining,
 'available_fp',v_farm.available_fp-v_cost,'inventory_id',p_inventory_id);
exception when unique_violation then
 raise exception 'This boost request was already processed. Refresh your inventory.';
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_start_plot_action(p_plot_id uuid, p_action_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid();
 v_plot public.yarnhub_farm_plots%rowtype;
 v_cost bigint:=0;
 v_duration interval;
 v_state jsonb;
begin
 if v_user is null then raise exception 'Please sign in to manage your farm.'; end if;
 if p_action_type is null or p_action_type not in ('water','fertilizer') then raise exception 'Choose Water or Fertilizer. Use the new Quick, Super or Instant accelerator controls for boosts.'; end if;
 v_state:=public.yarnhub_get_plot_growth(p_plot_id);
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 if v_plot.crop_key is null or v_plot.plot_status='empty' then raise exception 'Plant a crop before tending this plot.'; end if;
 if v_plot.growth_progress>=100 then raise exception 'This crop has completed its growth stage.'; end if;
 if p_action_type='water' then
   v_duration:=interval '5 minutes';
 elsif p_action_type='fertilizer' then
   v_duration:=interval '10 minutes';
 else
   v_cost:=case v_plot.crop_key
     when 'chili' then 200
     when 'beet' then 400
     when 'pumpkin' then 600
     when 'pineapple' then 800
     when 'apple' then 1000
     when 'orange' then 1200
     when 'grapes' then 1400
     when 'strawberry' then 1600
     when 'watermelon' then 1800
     else null end;
   if v_cost is null then raise exception 'Boost is not available for this crop.'; end if;
   v_duration:=interval '20 minutes';
   update public.yarnhub_farms set available_fp=available_fp-v_cost,updated_at=pg_catalog.now() where user_id=v_user and available_fp>=v_cost;
   if not found then raise exception 'You need % FP to boost this % crop.',v_cost,initcap(v_plot.crop_key); end if;
 end if;
 insert into public.yarnhub_farm_plot_actions(plot_id,action_type,started_at,completes_at,fp_cost)
 values(p_plot_id,p_action_type,pg_catalog.now(),pg_catalog.now()+v_duration,v_cost);
 return public.yarnhub_get_plot_growth(p_plot_id);
exception when unique_violation then
 raise exception 'This action is already running. Wait for its countdown to finish.';
end;
$function$;

REVOKE ALL ON FUNCTION public.yarnhub_apply_crop_boost(uuid,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_apply_crop_boost(uuid,text,uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.yarnhub_apply_sale_boost(uuid,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_apply_sale_boost(uuid,text,uuid) TO authenticated;