alter table public.yarnhub_farm_plots add column growth_seconds integer, add column ready_at timestamptz;
alter table public.yarnhub_farm_plots disable trigger yarnhub_validate_farm_planting;
update public.yarnhub_farm_plots set growth_seconds=case crop_key when 'chili' then 14400 when 'beet' then 28800 when 'pumpkin' then 43200 when 'pineapple' then 86400 when 'apple' then 129600 when 'orange' then 172800 when 'grapes' then 259200 when 'strawberry' then 345600 when 'watermelon' then 432000 end, ready_at=planted_at+(case crop_key when 'chili' then 14400 when 'beet' then 28800 when 'pumpkin' then 43200 when 'pineapple' then 86400 when 'apple' then 129600 when 'orange' then 172800 when 'grapes' then 259200 when 'strawberry' then 345600 when 'watermelon' then 432000 end)*interval '1 second' where plot_status<>'empty' and crop_key is not null and planted_at is not null;
create or replace function private.yarnhub_validate_farm_planting() returns trigger language plpgsql security definer set search_path='' as $$
declare farm_level integer; required_level integer; duration_seconds integer; planted_time timestamptz;
begin
 if old.plot_status<>'empty' or new.plot_status<>'planted' or old.crop_key is not null or old.planted_at is not null or old.growth_seconds is not null or old.ready_at is not null then raise exception 'This plot is not empty and cannot be planted again yet.'; end if;
 required_level:=case new.crop_key when 'chili' then 1 when 'beet' then 5 when 'pumpkin' then 15 when 'pineapple' then 30 when 'apple' then 60 when 'orange' then 100 when 'grapes' then 200 when 'strawberry' then 500 when 'watermelon' then 1000 end;
 duration_seconds:=case new.crop_key when 'chili' then 14400 when 'beet' then 28800 when 'pumpkin' then 43200 when 'pineapple' then 86400 when 'apple' then 129600 when 'orange' then 172800 when 'grapes' then 259200 when 'strawberry' then 345600 when 'watermelon' then 432000 end;
 if required_level is null or duration_seconds is null then raise exception 'Unknown crop selected.'; end if;
 select f.level into farm_level from public.yarnhub_farms f where f.id=new.farm_id and f.user_id=(select auth.uid());
 if farm_level is null then raise exception 'Farm not found or access denied.'; end if;
 if farm_level<required_level then raise exception 'This crop is locked until farm level %.',required_level; end if;
 planted_time:=pg_catalog.clock_timestamp();new.planted_at:=planted_time;new.growth_seconds:=duration_seconds;new.ready_at:=planted_time+duration_seconds*interval '1 second';return new;
end;$$;
revoke all on function private.yarnhub_validate_farm_planting() from public,anon,authenticated;
alter table public.yarnhub_farm_plots enable trigger yarnhub_validate_farm_planting;
alter table public.yarnhub_farm_plots add constraint yarnhub_farm_plot_growth_consistency check ((plot_status='empty' and crop_key is null and planted_at is null and growth_seconds is null and ready_at is null) or (plot_status in ('planted','growing','mature') and crop_key is not null and planted_at is not null and growth_seconds>0 and ready_at is not null));
grant select (growth_seconds,ready_at) on public.yarnhub_farm_plots to authenticated;
