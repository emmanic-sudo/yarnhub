-- YHbet Phase 17E: accelerate genuine historical results coverage without weakening model quality gates.
-- Sportmonks supports up to 100-day date ranges; use 90-day windows and a 5-minute cooldown.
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
   if v_last_attempt is not null and v_last_attempt>now()-interval '5 minutes' then return jsonb_build_object('available',false,'reason','cooldown'); end if;
   v_end:=least(v_cursor+89,current_date-1);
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
