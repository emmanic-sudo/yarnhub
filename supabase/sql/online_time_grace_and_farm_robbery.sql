-- Applied Supabase migration: online_time_grace_and_farm_robbery
-- Active time credits the gap since the previous heartbeat, capped at 30 minutes.
-- Robbery requires a fully grown, harvest-ready crop and at least five hours
-- of confirmed offline time after the hidden 30-minute grace period.

create or replace function public.yarnhub_rank_heartbeat()
returns jsonb language plpgsql security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
 uid uuid := (select auth.uid());
 p public.yarnhub_member_rank_progress%rowtype;
 added integer := 0;
 v_now timestamptz := clock_timestamp();
begin
 if uid is null then raise exception 'Sign in required'; end if;
 insert into public.yarnhub_member_rank_progress(user_id) values(uid) on conflict(user_id) do nothing;
 select * into p from public.yarnhub_member_rank_progress where user_id=uid for update;
 if p.last_heartbeat_at is not null then
  if extract(epoch from (v_now-p.last_heartbeat_at)) <= 1800 then
   added := greatest(0,floor(extract(epoch from (v_now-p.last_heartbeat_at)))::integer);
  else
   added := 0;
  end if;
 end if;
 update public.yarnhub_member_rank_progress set active_seconds=active_seconds+added,last_heartbeat_at=v_now,updated_at=v_now where user_id=uid;
 perform app_private.yarnhub_refresh_member_rank(uid);
 return jsonb_build_object('seconds_added',added,'active_seconds',p.active_seconds+added);
end
$function$;

do $migration$
declare v_def text; v_old text; v_new text;
begin
 select pg_get_functiondef('public.yarnhub_get_robbery_targets()'::regprocedure) into v_def;
 v_old := 'where f.user_id<>v_uid and p.crop_key is not null';
 v_new := 'where f.user_id<>v_uid and exists (select 1 from public.yarnhub_member_rank_progress rp where rp.user_id=f.user_id and rp.last_heartbeat_at is not null and rp.last_heartbeat_at <= clock_timestamp()-interval ''5 hours 30 minutes'') and p.crop_key is not null';
 if position(v_old in v_def)=0 then raise exception 'Robbery target eligibility clause not found'; end if;
 execute replace(v_def,v_old,v_new);
 select pg_get_functiondef('public.yarnhub_steal_farm_harvest(uuid)'::regprocedure) into v_def;
 v_old := 'v_reward bigint; v_ready timestamptz; v_now timestamptz := clock_timestamp();';
 v_new := 'v_reward bigint; v_ready timestamptz; v_now timestamptz := clock_timestamp(); v_last_seen timestamptz;';
 if position(v_old in v_def)=0 then raise exception 'Robbery function declaration not found'; end if;
 v_def := replace(v_def,v_old,v_new);
 v_old := 'select f.* into v_victim_farm from public.yarnhub_farms f where f.id=v_plot.farm_id;';
 v_new := v_old || E'\n select rp.last_heartbeat_at into v_last_seen from public.yarnhub_member_rank_progress rp where rp.user_id=v_victim_farm.user_id for update;\n if v_last_seen is null or v_last_seen > v_now-interval ''5 hours 30 minutes'' then raise exception ''The farm owner must be offline for at least 5 hours after the 30-minute grace period.''; end if;';
 if position(v_old in v_def)=0 then raise exception 'Victim farm lookup not found'; end if;
 execute replace(v_def,v_old,v_new);
 select pg_get_functiondef('public.yarnhub_get_profile_wallet_presence(text)'::regprocedure) into v_def;
 v_old := 'v_last_seen>=now()-interval ''90 seconds''';
 v_new := 'v_last_seen>=now()-interval ''30 minutes''';
 if position(v_old in v_def)=0 then raise exception 'Profile presence threshold not found'; end if;
 execute replace(v_def,v_old,v_new);
end
$migration$;