-- YarnHub YHbet Phase 14D: scheduled, authenticated provider sync.
create table if not exists app_private.yarnhub_football_provider_cron_config(
 id boolean primary key default true check(id),
 owner_user_id uuid not null references auth.users(id),
 created_at timestamptz not null default now()
);
alter table app_private.yarnhub_football_provider_cron_config enable row level security;
revoke all on app_private.yarnhub_football_provider_cron_config from public,anon,authenticated;
insert into app_private.yarnhub_football_provider_cron_config(id,owner_user_id)
select true,user_id from app_private.yarnhub_platform_roles where role='owner' order by user_id asc limit 1
on conflict(id) do update set owner_user_id=excluded.owner_user_id;
do $$
begin
 if not exists(select 1 from vault.decrypted_secrets where name='yhbet_provider_cron_secret') then
  perform vault.create_secret(encode(gen_random_bytes(32),'hex'),'yhbet_provider_cron_secret','YHbet scheduled provider sync shared secret');
 end if;
 if not exists(select 1 from vault.decrypted_secrets where name='yhbet_project_url') then
  perform vault.create_secret('https://ylikssojlqsbgrglcrdr.supabase.co','yhbet_project_url','YarnHub Supabase project URL');
 end if;
end $$;
CREATE OR REPLACE FUNCTION public.yarnhub_provider_cron_authorized(p_secret text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce((select decrypted_secret=p_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret' limit 1),false);
$function$

revoke all on function public.yarnhub_provider_cron_authorized(text) from public;
grant execute on function public.yarnhub_provider_cron_authorized(text) to anon,authenticated;
CREATE OR REPLACE FUNCTION public.yarnhub_provider_cron_run(p_secret text, p_fixtures jsonb, p_details jsonb DEFAULT '[]'::jsonb, p_catalogue jsonb DEFAULT '[]'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_owner uuid;v_import jsonb;v_catalogue jsonb:='{}'::jsonb;v_detail jsonb;v_detail_count integer:=0;v_markets jsonb;
begin
 if not public.yarnhub_provider_cron_authorized(p_secret) then raise exception 'Invalid scheduled provider credential' using errcode='insufficient_privilege'; end if;
 if jsonb_typeof(coalesce(p_fixtures,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_fixtures,'[]'::jsonb))>500 then raise exception 'Invalid fixture batch'; end if;
 if jsonb_typeof(coalesce(p_details,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_details,'[]'::jsonb))>20 then raise exception 'Invalid provider details batch'; end if;
 if jsonb_typeof(coalesce(p_catalogue,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_catalogue,'[]'::jsonb))>1000 then raise exception 'Invalid provider catalogue batch'; end if;
 select owner_user_id into v_owner from app_private.yarnhub_football_provider_cron_config where id=true;
 if v_owner is null then raise exception 'Provider cron Owner identity is not configured'; end if;
 perform set_config('request.jwt.claim.sub',v_owner::text,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',v_owner::text,'role','authenticated')::text,true);
 if jsonb_array_length(coalesce(p_catalogue,'[]'::jsonb))>0 then
  select public.yarnhub_owner_football_ingest_market_catalog(p_catalogue) into v_catalogue;
 end if;
 select public.yarnhub_owner_import_football_fixtures('sportmonks',coalesce(p_fixtures,'[]'::jsonb),200) into v_import;
 for v_detail in select value from jsonb_array_elements(coalesce(p_details,'[]'::jsonb))
 loop
  perform public.yarnhub_owner_football_ingest_provider_details(
   (v_detail->>'external_fixture_id')::bigint,'sportmonks',
   coalesce(v_detail->'events','[]'::jsonb),
   coalesce(v_detail->'prematch_odds','[]'::jsonb),
   coalesce(v_detail->'inplay_odds','[]'::jsonb));
  v_detail_count:=v_detail_count+1;
 end loop;
 select public.yarnhub_owner_football_auto_publish_provider_markets(1000) into v_markets;
 return jsonb_build_object('success',true,'import',v_import,'catalogue',v_catalogue,
  'details_processed',v_detail_count,'automatic_market_operations',v_markets);
end;$function$

revoke all on function public.yarnhub_provider_cron_run(text,jsonb,jsonb,jsonb) from public;
grant execute on function public.yarnhub_provider_cron_run(text,jsonb,jsonb,jsonb) to anon,authenticated;
select cron.unschedule(jobid) from cron.job where jobname in ('yhbet-provider-sync','yhbet-provider-catalogue-refresh');
select cron.schedule('yhbet-provider-sync','*/10 * * * *',
 $job$select net.http_post(
  url:=(select decrypted_secret from vault.decrypted_secrets where name='yhbet_project_url')||'/functions/v1/yarnhub-football-provider',
  headers:=jsonb_build_object('Content-Type','application/json','x-yhbet-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret')),
  body:='{"refresh_catalogue":false,"source":"pg_cron"}'::jsonb,timeout_milliseconds:=60000
 )$job$);
select cron.schedule('yhbet-provider-catalogue-refresh','15 3 * * *',
 $job$select net.http_post(
  url:=(select decrypted_secret from vault.decrypted_secrets where name='yhbet_project_url')||'/functions/v1/yarnhub-football-provider',
  headers:=jsonb_build_object('Content-Type','application/json','x-yhbet-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret')),
  body:='{"refresh_catalogue":true,"source":"pg_cron"}'::jsonb,timeout_milliseconds:=60000
 )$job$);
