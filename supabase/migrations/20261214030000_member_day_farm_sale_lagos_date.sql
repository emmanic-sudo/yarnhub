-- Crop sales must be attributed to the Nigeria calendar day for Member of the Day.
create or replace function public.yarnhub_harvest_and_sell(p_plot_id uuid)
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare
 v_user uuid:=auth.uid(); v_plot public.yarnhub_farm_plots%rowtype; v_farm public.yarnhub_farms%rowtype;
 v_sale_id bigint; v_reward bigint; v_now timestamptz:=pg_catalog.clock_timestamp();
begin
 if v_user is null then raise exception 'Please sign in to harvest.'; end if;
 perform public.yarnhub_get_plot_growth(p_plot_id);
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 if v_plot.crop_key is null or v_plot.planted_at is null then raise exception 'There is no crop to harvest in this plot.'; end if;
 if v_plot.growth_progress<100 or v_plot.growth_completed_at is null then raise exception 'Your crop must reach 100%% growth before harvesting.'; end if;
 if v_plot.harvest_ready_at is null or v_plot.harvest_ready_at>v_now then raise exception 'Your crop is still in its harvest waiting period.'; end if;
 v_reward:=case v_plot.crop_key when 'chili' then 10000 when 'beet' then 1000 when 'pumpkin' then 1500 when 'pineapple' then 2000 when 'apple' then 4000 when 'orange' then 8000 when 'grapes' then 15000 when 'strawberry' then 30000 when 'watermelon' then 40000 else null end;
 if v_reward is null then raise exception 'Farm Point reward for this crop has not been configured yet.'; end if;
 select * into v_farm from public.yarnhub_farms f where f.id=v_plot.farm_id and f.user_id=v_user for update;
 if not found then raise exception 'Your farm could not be found.'; end if;
 insert into app_private.yarnhub_farm_harvest_sales(user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_awarded,member_day_points_awarded,sold_at)
 values(v_user,v_farm.id,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_reward,5,v_now) on conflict(plot_id,crop_planted_at) do nothing returning id into v_sale_id;
 if v_sale_id is null then raise exception 'This crop has already been sold.'; end if;
 update public.yarnhub_farms set level=level+1,available_fp=available_fp+v_reward,lifetime_fp=lifetime_fp+v_reward,updated_at=v_now where id=v_farm.id;
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,farm_sale_points) values((v_now at time zone 'Africa/Lagos')::date,v_user,5)
 on conflict(competition_date,user_id) do update set farm_sale_points=app_private.yarnhub_member_day_points.farm_sale_points+5,updated_at=v_now;
 update public.yarnhub_farm_plots set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,telegram_reduction_percent=0 where id=v_plot.id;
 return jsonb_build_object('success',true,'sale_id',v_sale_id,'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,'farm_points_awarded',v_reward,'member_day_points_awarded',5,'available_fp',v_farm.available_fp+v_reward,'lifetime_fp',v_farm.lifetime_fp+v_reward,'level',v_farm.level+1,'sold_at',v_now);
end;$function$;
