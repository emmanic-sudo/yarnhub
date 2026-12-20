-- YarnHub Phase 17B: scheduled historical results backfill for Emmanic's odds model.
-- One 30-day window per six hours. Sportmonks v3 date-range endpoint supports up to 100 days.
-- Only completed fixtures with final scores are imported as confirmed historical results.

create table if not exists app_private.yarnhub_football_history_backfill (
 id boolean primary key default true check(id),
 next_start_date date not null default (current_date - 365),
 last_attempt_at timestamptz,
 last_success_at timestamptz,
 last_range_start date,
 last_range_end date,
 last_imported integer not null default 0,
 last_error text,
 updated_at timestamptz not null default now()
);
insert into app_private.yarnhub_football_history_backfill(id) values(true) on conflict(id) do nothing;
alter table app_private.yarnhub_football_history_backfill enable row level security;
revoke all on app_private.yarnhub_football_history_backfill from anon,authenticated;

create or replace function public.yarnhub_owner_import_football_historical_results(p_fixtures jsonb)
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare v_item jsonb; v_count integer:=0; v_skipped integer:=0; v_external_id bigint; v_home integer; v_away integer;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if jsonb_typeof(p_fixtures)<>'array' or jsonb_array_length(p_fixtures)>500 then raise exception 'Invalid historical fixture batch'; end if;
 for v_item in select value from jsonb_array_elements(p_fixtures) loop
  v_external_id:=nullif(v_item->>'external_id','')::bigint;
  v_home:=nullif(v_item->>'home_score','')::integer;
  v_away:=nullif(v_item->>'away_score','')::integer;
  if v_external_id is null or coalesce(v_item->>'match_status','')<>'finished' or v_home is null or v_away is null
   or nullif(v_item->>'home_team_name','') is null or nullif(v_item->>'away_team_name','') is null
   or nullif(v_item->>'starts_at','') is null then v_skipped:=v_skipped+1; continue; end if;
  insert into app_private.yarnhub_football_fixtures(
   provider_key,external_id,competition_external_id,competition_name,country_name,
   home_team_external_id,home_team_name,away_team_external_id,away_team_name,starts_at,
   provider_state_id,match_status,home_score,away_score,is_live,is_approved,is_suspended,
   provider_has_odds,raw_data,result_status,result_source,result_reason,result_submitted_at,result_confirmed_at,
   provider_state_name,synced_at,updated_at
  ) values(
   'sportmonks',v_external_id,nullif(v_item->>'competition_external_id','')::bigint,
   nullif(v_item->>'competition_name',''),nullif(v_item->>'country_name',''),
   nullif(v_item->>'home_team_external_id','')::bigint,trim(v_item->>'home_team_name'),
   nullif(v_item->>'away_team_external_id','')::bigint,trim(v_item->>'away_team_name'),
   (v_item->>'starts_at')::timestamptz,nullif(v_item->>'provider_state_id','')::integer,
   'finished',v_home,v_away,false,true,false,false,coalesce(v_item->'raw_data','{}'::jsonb),
   'confirmed','sportmonks','Imported as a completed historical result from Sportmonks.',now(),now(),
   nullif(v_item->>'provider_state_name',''),now(),now()
  )
  on conflict(provider_key,external_id) do update set
   competition_external_id=excluded.competition_external_id,competition_name=excluded.competition_name,country_name=excluded.country_name,
   home_team_external_id=excluded.home_team_external_id,home_team_name=excluded.home_team_name,
   away_team_external_id=excluded.away_team_external_id,away_team_name=excluded.away_team_name,
   starts_at=excluded.starts_at,provider_state_id=excluded.provider_state_id,provider_state_name=excluded.provider_state_name,
   match_status='finished',home_score=excluded.home_score,away_score=excluded.away_score,is_live=false,
   is_approved=true,is_suspended=false,raw_data=excluded.raw_data,result_status='confirmed',
   result_source='sportmonks',result_reason=excluded.result_reason,result_submitted_at=now(),result_confirmed_at=now(),
   synced_at=now(),updated_at=now()
  where app_private.yarnhub_football_fixtures.is_manual=false
   and (app_private.yarnhub_football_fixtures.result_source is null or app_private.yarnhub_football_fixtures.result_source='sportmonks');
  v_count:=v_count+1;
 end loop;
 return jsonb_build_object('success',true,'imported_confirmed_results',v_count,'skipped',v_skipped);
end;
$function$;
revoke all on function public.yarnhub_owner_import_football_historical_results(jsonb) from public,anon;
grant execute on function public.yarnhub_owner_import_football_historical_results(jsonb) to authenticated;

-- Replaces the scheduled dispatcher to add private, secret-gated history backfill actions.
create or replace function public.yarnhub_provider_cron_dispatch(p_secret text,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare v_secret text;v_result jsonb;v_markets jsonb;v_settlement jsonb;v_model jsonb;v_cursor date;v_end date;v_last_attempt timestamptz;v_count integer;
begin
 select decrypted_secret into v_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret' limit 1;
 if v_secret is null or v_secret<>p_secret then raise exception 'Invalid scheduled provider credential' using errcode='insufficient_privilege'; end if;
 if p_action='authorize' then return jsonb_build_object('authorized',true); end if;
 perform app_private.yarnhub_provider_cron_set_owner(p_secret);
 case p_action
  when 'catalogue' then
   if jsonb_typeof(coalesce(p_payload->'catalogue','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_payload->'catalogue','[]'::jsonb))>1000 then raise exception 'Invalid provider catalogue batch'; end if;
   select public.yarnhub_owner_football_ingest_market_catalog(coalesce(p_payload->'catalogue','[]'::jsonb)) into v_result; return v_result;
  when 'fixtures' then
   if jsonb_typeof(coalesce(p_payload->'fixtures','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_payload->'fixtures','[]'::jsonb))>500 then raise exception 'Invalid provider fixture batch'; end if;
   if jsonb_array_length(coalesce(p_payload->'fixtures','[]'::jsonb))=0 then return jsonb_build_object('success',true,'imported',0); end if;
   select public.yarnhub_owner_import_football_fixtures('sportmonks',p_payload->'fixtures',200) into v_result; return v_result;
  when 'historical_results' then
   if jsonb_typeof(coalesce(p_payload->'fixtures','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_payload->'fixtures','[]'::jsonb))>500 then raise exception 'Invalid historical results batch'; end if;
   select public.yarnhub_owner_import_football_historical_results(coalesce(p_payload->'fixtures','[]'::jsonb)) into v_result; return v_result;
  when 'history_status' then
   insert into app_private.yarnhub_football_history_backfill(id) values(true) on conflict(id) do nothing;
   select next_start_date,last_attempt_at into v_cursor,v_last_attempt from app_private.yarnhub_football_history_backfill where id=true for update;
   if v_cursor>=current_date then return jsonb_build_object('available',false,'reason','backfill_complete'); end if;
   if v_last_attempt is not null and v_last_attempt>now()-interval '6 hours' then return jsonb_build_object('available',false,'reason','cooldown'); end if;
   v_end:=least(v_cursor+29,current_date-1);
   update app_private.yarnhub_football_history_backfill set last_attempt_at=now(),last_range_start=v_cursor,last_range_end=v_end,updated_at=now() where id=true;
   return jsonb_build_object('available',true,'start_date',v_cursor,'end_date',v_end);
  when 'history_complete' then
   v_count:=greatest(0,least(coalesce((p_payload->>'imported')::integer,0),500));
   update app_private.yarnhub_football_history_backfill set next_start_date=last_range_end+1,last_success_at=now(),last_imported=v_count,last_error=null,updated_at=now()
    where id=true and last_range_start is not null and last_range_end is not null;
   return jsonb_build_object('success',true,'advanced',found,'next_start_date',(select next_start_date from app_private.yarnhub_football_history_backfill where id=true));
  when 'history_error' then
   update app_private.yarnhub_football_history_backfill set last_error=left(coalesce(p_payload->>'message','Historical data fetch failed'),400),updated_at=now() where id=true;
   return jsonb_build_object('success',true,'recorded',found);
  when 'detail' then
   if jsonb_typeof(p_payload)<>'object' or nullif(p_payload->>'external_fixture_id','') is null then raise exception 'Invalid provider detail row'; end if;
   if jsonb_array_length(coalesce(p_payload->'events','[]'::jsonb))>500 or jsonb_array_length(coalesce(p_payload->'prematch_odds','[]'::jsonb))>1500 or jsonb_array_length(coalesce(p_payload->'inplay_odds','[]'::jsonb))>1500 then raise exception 'Provider details payload exceeds allowed limits'; end if;
   select public.yarnhub_owner_football_ingest_provider_details((p_payload->>'external_fixture_id')::bigint,'sportmonks',
    coalesce(p_payload->'events','[]'::jsonb),coalesce(p_payload->'prematch_odds','[]'::jsonb),coalesce(p_payload->'inplay_odds','[]'::jsonb)) into v_result; return v_result;
  when 'finalize' then
   select public.yarnhub_owner_football_auto_publish_provider_markets(1000) into v_markets;
   select public.yarnhub_owner_emmanic_generate_upcoming_odds(250) into v_model;
   select public.yarnhub_provider_cron_settle(p_secret) into v_settlement;
   return jsonb_build_object('success',true,'automatic_market_operations',v_markets,'emmanic_odds_generation',v_model,'automatic_settlement',v_settlement);
  when 'emmanic_odds' then
   select public.yarnhub_owner_emmanic_generate_upcoming_odds(250) into v_model; return v_model;
  when 'error' then
   select public.yarnhub_owner_football_provider_error('sportmonks',coalesce(p_payload->>'status','error'),left(coalesce(p_payload->>'message','Provider sync failed'),500),nullif(p_payload->>'http_status','')::integer) into v_result; return v_result;
  else raise exception 'Unsupported provider cron action';
 end case;
end;
$function$;
revoke all on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) from public;
grant execute on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) to anon,authenticated;
