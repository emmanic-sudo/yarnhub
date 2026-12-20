-- YarnHub Phase 17A: Emmanic-owned automatic odds model foundation.
-- Uses only confirmed completed match scores. It withholds prices until each team
-- has at least 8 recent confirmed matches and the competition has 30 confirmed matches.

create table if not exists app_private.yarnhub_football_emmanic_model_runs (
 id uuid primary key default gen_random_uuid(),
 fixture_id uuid not null references app_private.yarnhub_football_fixtures(id) on delete cascade,
 model_version text not null default 'emmanic-poisson-v1',
 status text not null check (status in ('published','insufficient_history','invalid_data','suspended')),
 home_sample_size integer not null default 0,
 away_sample_size integer not null default 0,
 league_sample_size integer not null default 0,
 expected_home_goals numeric,
 expected_away_goals numeric,
 probabilities jsonb not null default '{}'::jsonb,
 generated_markets integer not null default 0,
 reason text,
 generated_at timestamptz not null default now()
);
create index if not exists yh_emmanic_model_fixture_time_idx
 on app_private.yarnhub_football_emmanic_model_runs(fixture_id,generated_at desc);
create table if not exists app_private.yarnhub_football_emmanic_model_audit (
 id bigint generated always as identity primary key,
 fixture_id uuid references app_private.yarnhub_football_fixtures(id) on delete set null,
 model_run_id uuid references app_private.yarnhub_football_emmanic_model_runs(id) on delete set null,
 action text not null,
 reason text not null,
 details jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
alter table app_private.yarnhub_football_emmanic_model_runs enable row level security;
alter table app_private.yarnhub_football_emmanic_model_audit enable row level security;
revoke all on app_private.yarnhub_football_emmanic_model_runs from anon,authenticated;
revoke all on app_private.yarnhub_football_emmanic_model_audit from anon,authenticated;

create or replace function public.yarnhub_owner_emmanic_generate_odds(p_fixture_id uuid)
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare
 f app_private.yarnhub_football_fixtures%rowtype;
 v_margin numeric;
 v_home_n integer:=0; v_away_n integer:=0; v_league_n integer:=0;
 v_home_gf numeric; v_home_ga numeric; v_away_gf numeric; v_away_ga numeric;
 v_lh numeric; v_la numeric; v_xh numeric; v_xa numeric;
 v_home_probs numeric[]:=array_fill(0::numeric,array[11]);
 v_away_probs numeric[]:=array_fill(0::numeric,array[11]);
 v_i integer; v_j integer; v_factorial numeric:=1; v_ph numeric:=0; v_pd numeric:=0; v_pa numeric:=0; v_btts numeric:=0;
 v_run uuid; v_market uuid; v_odds numeric; v_code text; v_label text; v_key text; v_prob numeric; v_created integer:=0;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 select * into f from app_private.yarnhub_football_fixtures where id=p_fixture_id for update;
 if not found then raise exception 'Fixture not found'; end if;
 if not f.is_approved or f.is_suspended or f.is_live or f.match_status not in ('scheduled','not_started') or f.starts_at<=now() then
  return jsonb_build_object('success',false,'status','suspended','reason','Only approved, unsuspended upcoming fixtures can receive pre-match model odds.');
 end if;
 select football_bookmaker_margin_percent into v_margin from app_private.yarnhub_economy_settings where id=1;
 if v_margin is null or v_margin<0 or v_margin>=50 then raise exception 'Invalid Emmanic model margin'; end if;
 with h as (
  select starts_at,home_team_external_id team_id,home_score gf,away_score ga from app_private.yarnhub_football_fixtures
  where competition_external_id=f.competition_external_id and match_status='finished' and result_status='confirmed' and home_score is not null and away_score is not null
  union all
  select starts_at,away_team_external_id team_id,away_score gf,home_score ga from app_private.yarnhub_football_fixtures
  where competition_external_id=f.competition_external_id and match_status='finished' and result_status='confirmed' and home_score is not null and away_score is not null
 ), hn as (select * from h where team_id=f.home_team_external_id order by starts_at desc limit 20),
 an as (select * from h where team_id=f.away_team_external_id order by starts_at desc limit 20)
 select (select count(*) from hn),(select avg(gf) from hn),(select avg(ga) from hn),
  (select count(*) from an),(select avg(gf) from an),(select avg(ga) from an),
  (select count(*) from app_private.yarnhub_football_fixtures where competition_external_id=f.competition_external_id
   and match_status='finished' and result_status='confirmed' and home_score is not null and away_score is not null),
  (select avg(home_score) from app_private.yarnhub_football_fixtures where competition_external_id=f.competition_external_id
   and match_status='finished' and result_status='confirmed' and home_score is not null and away_score is not null),
  (select avg(away_score) from app_private.yarnhub_football_fixtures where competition_external_id=f.competition_external_id
   and match_status='finished' and result_status='confirmed' and home_score is not null and away_score is not null)
 into v_home_n,v_home_gf,v_home_ga,v_away_n,v_away_gf,v_away_ga,v_league_n,v_lh,v_la;
 if v_home_n<8 or v_away_n<8 or v_league_n<30 or v_lh is null or v_la is null or v_lh<=0 or v_la<=0 then
  insert into app_private.yarnhub_football_emmanic_model_runs(fixture_id,status,home_sample_size,away_sample_size,league_sample_size,reason)
  values(p_fixture_id,'insufficient_history',v_home_n,v_away_n,v_league_n,
   'Automatic odds withheld: need at least 8 confirmed recent matches per team and 30 confirmed league matches.');
  return jsonb_build_object('success',true,'status','insufficient_history','home_sample_size',v_home_n,
   'away_sample_size',v_away_n,'league_sample_size',v_league_n,'minimum_team_matches',8,'minimum_league_matches',30,'published_markets',0);
 end if;
 v_xh:=greatest(0.15,least(4.5,v_lh*(v_home_gf/v_lh)*(v_away_ga/v_lh)));
 v_xa:=greatest(0.15,least(4.5,v_la*(v_away_gf/v_la)*(v_home_ga/v_la)));
 for v_i in 0..10 loop
  v_factorial:=1;
  if v_i>1 then for v_j in 2..v_i loop v_factorial:=v_factorial*v_j; end loop; end if;
  v_home_probs[v_i+1]:=exp(-v_xh)*power(v_xh,v_i)/v_factorial;
  v_away_probs[v_i+1]:=exp(-v_xa)*power(v_xa,v_i)/v_factorial;
 end loop;
 for v_i in 0..10 loop for v_j in 0..10 loop
  if v_i>v_j then v_ph:=v_ph+v_home_probs[v_i+1]*v_away_probs[v_j+1];
  elsif v_i=v_j then v_pd:=v_pd+v_home_probs[v_i+1]*v_away_probs[v_j+1];
  else v_pa:=v_pa+v_home_probs[v_i+1]*v_away_probs[v_j+1]; end if;
  if v_i>0 and v_j>0 then v_btts:=v_btts+v_home_probs[v_i+1]*v_away_probs[v_j+1]; end if;
 end loop; end loop;
 if v_ph<=0 or v_pd<=0 or v_pa<=0 or v_btts<=0 or v_btts>=1 then
  insert into app_private.yarnhub_football_emmanic_model_runs(fixture_id,status,home_sample_size,away_sample_size,league_sample_size,expected_home_goals,expected_away_goals,reason)
  values(p_fixture_id,'invalid_data',v_home_n,v_away_n,v_league_n,v_xh,v_xa,'Probability calculation fell outside valid bounds.');
  return jsonb_build_object('success',false,'status','invalid_data','published_markets',0);
 end if;
 insert into app_private.yarnhub_football_emmanic_model_runs
  (fixture_id,status,home_sample_size,away_sample_size,league_sample_size,expected_home_goals,expected_away_goals,probabilities,reason)
 values(p_fixture_id,'published',v_home_n,v_away_n,v_league_n,round(v_xh,4),round(v_xa,4),
  jsonb_build_object('home',v_ph,'draw',v_pd,'away',v_pa,'btts_yes',v_btts,'btts_no',1-v_btts),
  'Emmanic Poisson model v1; based on confirmed same-competition results. No provider odds used.')
 returning id into v_run;
 for v_code,v_label in select * from (values ('match_winner','Match Winner'),('both_teams_score','Both Teams To Score')) x(code,label) loop
  select id into v_market from app_private.yarnhub_football_markets
   where fixture_id=p_fixture_id and odds_source='emmanic_model' and provider_market_id='emmanic:model:v1:'||v_code
   order by created_at desc limit 1 for update;
  if v_market is null then
   insert into app_private.yarnhub_football_markets
    (fixture_id,market_code,market_label,status,provider_verified,odds_source,provider_market_id,created_by,updated_by,admin_reason,auto_suspended,last_auto_publish_at)
   values(p_fixture_id,v_code,v_label,'open',false,'emmanic_model','emmanic:model:v1:'||v_code,auth.uid(),auth.uid(),
    'Automatically generated by Emmanic model v1 from confirmed match history.',false,now()) returning id into v_market;
  else
   update app_private.yarnhub_football_markets set status='open',auto_suspended=false,auto_suspend_reason=null,
    admin_reason='Automatically refreshed by Emmanic model v1.',last_auto_publish_at=now(),updated_at=now(),updated_by=auth.uid()
   where id=v_market;
  end if;
  if v_code='match_winner' then
   for v_key,v_label,v_prob in select * from (values ('home',f.home_team_name,v_ph),('draw','Draw',v_pd),('away',f.away_team_name,v_pa)) x(k,l,p) loop
    v_odds:=round(1+(1/v_prob-1)*(1-v_margin/100),4);
    insert into app_private.yarnhub_football_market_selections(market_id,selection_key,selection_label,provider_selection_id,provider_decimal_odds,offered_decimal_odds,is_active,updated_at)
    values(v_market,v_key,v_label,'emmanic:'||v_run::text||':'||v_key,1/v_prob,v_odds,true,now())
    on conflict(market_id,selection_key) do update set selection_label=excluded.selection_label,provider_selection_id=excluded.provider_selection_id,
     provider_decimal_odds=excluded.provider_decimal_odds,offered_decimal_odds=excluded.offered_decimal_odds,is_active=true,updated_at=now();
   end loop;
  else
   for v_key,v_label,v_prob in select * from (values ('yes','Yes',v_btts),('no','No',1-v_btts)) x(k,l,p) loop
    v_odds:=round(1+(1/v_prob-1)*(1-v_margin/100),4);
    insert into app_private.yarnhub_football_market_selections(market_id,selection_key,selection_label,provider_selection_id,provider_decimal_odds,offered_decimal_odds,is_active,updated_at)
    values(v_market,v_key,v_label,'emmanic:'||v_run::text||':'||v_key,1/v_prob,v_odds,true,now())
    on conflict(market_id,selection_key) do update set selection_label=excluded.selection_label,provider_selection_id=excluded.provider_selection_id,
     provider_decimal_odds=excluded.provider_decimal_odds,offered_decimal_odds=excluded.offered_decimal_odds,is_active=true,updated_at=now();
   end loop;
  end if;
  v_created:=v_created+1;
 end loop;
 insert into app_private.yarnhub_football_emmanic_model_audit(fixture_id,model_run_id,action,reason,details)
 values(p_fixture_id,v_run,'odds_published','Automatic Emmanic model publication.',
  jsonb_build_object('home_xg',v_xh,'away_xg',v_xa,'home_probability',v_ph,'draw_probability',v_pd,
   'away_probability',v_pa,'btts_probability',v_btts,'margin_percent',v_margin,'team_samples',jsonb_build_array(v_home_n,v_away_n),'league_sample',v_league_n));
 return jsonb_build_object('success',true,'status','published','model_run_id',v_run,'home_expected_goals',round(v_xh,4),
  'away_expected_goals',round(v_xa,4),'home_probability',round(v_ph,6),'draw_probability',round(v_pd,6),
  'away_probability',round(v_pa,6),'btts_yes_probability',round(v_btts,6),'published_markets',v_created,'margin_percent',v_margin);
end;
$function$;
revoke all on function public.yarnhub_owner_emmanic_generate_odds(uuid) from public,anon;
grant execute on function public.yarnhub_owner_emmanic_generate_odds(uuid) to authenticated;

create or replace function public.yarnhub_owner_emmanic_generate_upcoming_odds(p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare r record; v_result jsonb; v_examined integer:=0; v_published integer:=0; v_insufficient integer:=0; v_failed integer:=0;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 for r in select id from app_private.yarnhub_football_fixtures
  where is_approved and not is_suspended and not is_live and match_status in ('scheduled','not_started') and starts_at>now()
  order by starts_at limit greatest(1,least(coalesce(p_limit,100),500))
 loop
  v_examined:=v_examined+1;
  begin
   v_result:=public.yarnhub_owner_emmanic_generate_odds(r.id);
   if v_result->>'status'='published' then v_published:=v_published+1;
   elsif v_result->>'status'='insufficient_history' then v_insufficient:=v_insufficient+1;
   else v_failed:=v_failed+1; end if;
  exception when others then
   v_failed:=v_failed+1;
   insert into app_private.yarnhub_football_emmanic_model_audit(fixture_id,action,reason,details)
   values(r.id,'generation_error','Automatic model generation failed.',jsonb_build_object('error',left(sqlerrm,300)));
  end;
 end loop;
 return jsonb_build_object('success',true,'fixtures_examined',v_examined,'markets_published',v_published,'insufficient_history',v_insufficient,'failed',v_failed);
end;
$function$;
revoke all on function public.yarnhub_owner_emmanic_generate_upcoming_odds(integer) from public,anon;
grant execute on function public.yarnhub_owner_emmanic_generate_upcoming_odds(integer) to authenticated;

create or replace function public.yarnhub_provider_cron_dispatch(p_secret text,p_action text,p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare v_secret text;v_result jsonb;v_markets jsonb;v_settlement jsonb;v_model jsonb;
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
   if jsonb_typeof(coalesce(p_payload->'fixtures','[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_payload->'fixtures','[]'::jsonb))>500 then raise exception 'Invalid fixture batch'; end if;
   if jsonb_array_length(coalesce(p_payload->'fixtures','[]'::jsonb))=0 then return jsonb_build_object('success',true,'imported',0); end if;
   select public.yarnhub_owner_import_football_fixtures('sportmonks',p_payload->'fixtures',200) into v_result; return v_result;
  when 'detail' then
   if jsonb_typeof(p_payload)<>'object' or nullif(p_payload->>'external_fixture_id','') is null then raise exception 'Invalid provider detail row'; end if;
   if jsonb_array_length(coalesce(p_payload->'events','[]'::jsonb))>500 or jsonb_array_length(coalesce(p_payload->'prematch_odds','[]'::jsonb))>1500
    or jsonb_array_length(coalesce(p_payload->'inplay_odds','[]'::jsonb))>1500 then raise exception 'Provider details payload exceeds allowed limits'; end if;
   select public.yarnhub_owner_football_ingest_provider_details((p_payload->>'external_fixture_id')::bigint,'sportmonks',
    coalesce(p_payload->'events','[]'::jsonb),coalesce(p_payload->'prematch_odds','[]'::jsonb),coalesce(p_payload->'inplay_odds','[]'::jsonb)) into v_result;
   return v_result;
  when 'finalize' then
   select public.yarnhub_owner_football_auto_publish_provider_markets(1000) into v_markets;
   select public.yarnhub_owner_emmanic_generate_upcoming_odds(250) into v_model;
   select public.yarnhub_provider_cron_settle(p_secret) into v_settlement;
   return jsonb_build_object('success',true,'automatic_market_operations',v_markets,'emmanic_odds_generation',v_model,'automatic_settlement',v_settlement);
  when 'emmanic_odds' then
   select public.yarnhub_owner_emmanic_generate_upcoming_odds(250) into v_model; return v_model;
  when 'error' then
   select public.yarnhub_owner_football_provider_error('sportmonks',coalesce(p_payload->>'status','error'),
    left(coalesce(p_payload->>'message','Provider sync failed'),500),nullif(p_payload->>'http_status','')::integer) into v_result;
   return v_result;
  else raise exception 'Unsupported provider cron action';
 end case;
end;
$function$;
revoke all on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) from public;
grant execute on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) to anon,authenticated;
