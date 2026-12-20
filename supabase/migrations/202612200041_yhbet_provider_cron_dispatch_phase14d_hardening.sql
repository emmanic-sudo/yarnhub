-- YHbet Phase 14D hardening: single Vault-secret dispatch endpoint for cron.
CREATE OR REPLACE FUNCTION app_private.yarnhub_provider_cron_set_owner(p_secret text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_owner uuid;v_secret text;
begin
 select decrypted_secret into v_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret' limit 1;
 if v_secret is null or v_secret<>p_secret then raise exception 'Invalid scheduled provider credential' using errcode='insufficient_privilege'; end if;
 select owner_user_id into v_owner from app_private.yarnhub_football_provider_cron_config where id=true;
 if v_owner is null then raise exception 'Provider cron Owner identity is not configured'; end if;
 perform set_config('request.jwt.claim.sub',v_owner::text,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',v_owner::text,'role','authenticated')::text,true);
 return v_owner;
end;$function$
;
revoke all on function app_private.yarnhub_provider_cron_set_owner(text) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.yarnhub_provider_cron_dispatch(p_secret text, p_action text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_secret text;v_result jsonb;v_markets jsonb;v_settlement jsonb;v_external_id bigint;
begin
 select decrypted_secret into v_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret' limit 1;
 if v_secret is null or v_secret<>p_secret then raise exception 'Invalid scheduled provider credential' using errcode='insufficient_privilege'; end if;
 if p_action='authorize' then return jsonb_build_object('authorized',true); end if;
 perform app_private.yarnhub_provider_cron_set_owner(p_secret);
 case p_action
  when 'catalogue' then
   if jsonb_typeof(coalesce(p_payload->'catalogue','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_payload->'catalogue','[]'::jsonb))>1000 then raise exception 'Invalid provider catalogue batch'; end if;
   select public.yarnhub_owner_football_ingest_market_catalog(coalesce(p_payload->'catalogue','[]'::jsonb)) into v_result;
   return v_result;
  when 'fixtures' then
   if jsonb_typeof(coalesce(p_payload->'fixtures','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_payload->'fixtures','[]'::jsonb))>500 then raise exception 'Invalid fixture batch'; end if;
   if jsonb_array_length(coalesce(p_payload->'fixtures','[]'::jsonb))=0 then return jsonb_build_object('success',true,'imported',0); end if;
   select public.yarnhub_owner_import_football_fixtures('sportmonks',p_payload->'fixtures',200) into v_result;
   return v_result;
  when 'detail' then
   if jsonb_typeof(p_payload)<>'object' or nullif(p_payload->>'external_fixture_id','') is null then raise exception 'Invalid provider detail row'; end if;
   if jsonb_array_length(coalesce(p_payload->'events','[]'::jsonb))>500
    or jsonb_array_length(coalesce(p_payload->'prematch_odds','[]'::jsonb))>1500
    or jsonb_array_length(coalesce(p_payload->'inplay_odds','[]'::jsonb))>1500 then raise exception 'Provider details payload exceeds allowed limits'; end if;
   select public.yarnhub_owner_football_ingest_provider_details(
    (p_payload->>'external_fixture_id')::bigint,'sportmonks',
    coalesce(p_payload->'events','[]'::jsonb),coalesce(p_payload->'prematch_odds','[]'::jsonb),
    coalesce(p_payload->'inplay_odds','[]'::jsonb)) into v_result;
   return v_result;
  when 'finalize' then
   select public.yarnhub_owner_football_auto_publish_provider_markets(1000) into v_markets;
   select public.yarnhub_provider_cron_settle(p_secret) into v_settlement;
   return jsonb_build_object('success',true,'automatic_market_operations',v_markets,'automatic_settlement',v_settlement);
  when 'error' then
   select public.yarnhub_owner_football_provider_error('sportmonks',
    coalesce(p_payload->>'status','error'),left(coalesce(p_payload->>'message','Provider sync failed'),500),
    nullif(p_payload->>'http_status','')::integer) into v_result;
   return v_result;
  else raise exception 'Unsupported provider cron action';
 end case;
end;$function$
;
revoke all on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) from public;
grant execute on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) to anon,authenticated;
drop function if exists public.yarnhub_provider_cron_run(text,jsonb,jsonb,jsonb);
drop function if exists public.yarnhub_provider_cron_import_fixtures(text,jsonb);
drop function if exists public.yarnhub_provider_cron_ingest_catalogue(text,jsonb);
drop function if exists public.yarnhub_provider_cron_ingest_detail(text,jsonb);
drop function if exists public.yarnhub_provider_cron_finalize(text);
drop function if exists public.yarnhub_provider_cron_error(text,text,text,integer);
drop function if exists public.yarnhub_provider_cron_authorized(text);
select cron.unschedule(jobid) from cron.job where jobname='yhbet-provider-sync';
select cron.schedule('yhbet-provider-sync','*/5 * * * *',
 $job$select net.http_post(
  url:=(select decrypted_secret from vault.decrypted_secrets where name='yhbet_project_url')||'/functions/v1/yarnhub-football-provider',
  headers:=jsonb_build_object('Content-Type','application/json','x-yhbet-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret')),
  body:='{"refresh_catalogue":false,"source":"pg_cron"}'::jsonb,timeout_milliseconds:=60000
 )$job$);
