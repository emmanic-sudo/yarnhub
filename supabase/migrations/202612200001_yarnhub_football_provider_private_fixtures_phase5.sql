begin;
create table if not exists app_private.yarnhub_football_providers (
 provider_key text primary key, display_name text not null, enabled boolean not null default true,
 last_sync_at timestamptz, last_sync_status text not null default 'not_configured'
 check(last_sync_status in ('not_configured','success','error','rate_limited')),
 last_sync_message text,last_http_status integer,updated_at timestamptz not null default now()
);
insert into app_private.yarnhub_football_providers(provider_key,display_name,last_sync_status,last_sync_message)
values('sportmonks','Sportmonks Football API','not_configured','Provider adapter installed; secure API token not configured.')
on conflict(provider_key) do nothing;
create table if not exists app_private.yarnhub_football_competitions(
 id bigint generated always as identity primary key,provider_key text not null references app_private.yarnhub_football_providers,
 external_id bigint not null,name text not null,country_name text,season_external_id bigint,
 is_available boolean not null default true,raw_data jsonb not null default '{}',synced_at timestamptz not null default now(),
 unique(provider_key,external_id));
create table if not exists app_private.yarnhub_football_teams(
 id bigint generated always as identity primary key,provider_key text not null references app_private.yarnhub_football_providers,
 external_id bigint not null,name text not null,short_code text,image_url text,raw_data jsonb not null default '{}',
 synced_at timestamptz not null default now(),unique(provider_key,external_id));
create table if not exists app_private.yarnhub_football_fixtures(
 id uuid primary key default gen_random_uuid(),provider_key text not null references app_private.yarnhub_football_providers,
 external_id bigint,competition_external_id bigint,competition_name text,country_name text,
 home_team_external_id bigint,home_team_name text not null,away_team_external_id bigint,away_team_name text not null,
 starts_at timestamptz not null,provider_state_id integer,match_status text not null default 'scheduled',
 home_score integer,away_score integer,is_live boolean not null default false,is_approved boolean not null default false,
 is_suspended boolean not null default false,is_manual boolean not null default false,provider_has_odds boolean not null default false,
 raw_data jsonb not null default '{}',synced_at timestamptz,created_by uuid,updated_by uuid,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 unique(provider_key,external_id),check(home_team_name<>away_team_name));
create index if not exists yarnhub_football_fixtures_start_idx on app_private.yarnhub_football_fixtures(starts_at);
create index if not exists yarnhub_football_fixtures_approved_start_idx on app_private.yarnhub_football_fixtures(is_approved,is_suspended,starts_at);
create index if not exists yarnhub_football_fixtures_competition_idx on app_private.yarnhub_football_fixtures(competition_external_id,starts_at);
create table if not exists app_private.yarnhub_football_fixture_events(
 id bigint generated always as identity primary key,fixture_id uuid not null references app_private.yarnhub_football_fixtures,
 provider_key text not null,external_event_id bigint,event_type text not null,minute integer,extra_minute integer,
 team_name text,player_name text,detail text,raw_data jsonb not null default '{}',occurred_at timestamptz,
 created_at timestamptz not null default now(),unique(provider_key,external_event_id));
create table if not exists app_private.yarnhub_football_market_catalog(
 market_code text primary key,market_name text not null,enabled boolean not null default false,
 provider_support_required boolean not null default true,notes text,updated_at timestamptz not null default now());
insert into app_private.yarnhub_football_market_catalog(market_code,market_name,enabled,notes) values
('match_winner','Match winner (1X2)',false,'Requires verified provider odds and settlement coverage.'),
('double_chance','Double chance',false,'Requires verified provider odds and settlement coverage.'),
('over_under_goals','Over/Under goals',false,'Requires verified provider odds and settlement coverage.'),
('both_teams_score','Both teams to score',false,'Requires verified provider odds and settlement coverage.'),
('correct_score','Correct score',false,'Requires verified provider odds and settlement coverage.'),
('half_time_result','Half-time result',false,'Requires verified provider odds and settlement coverage.'),
('half_time_full_time','Half-time/full-time',false,'Requires verified provider odds and settlement coverage.'),
('total_corners','Total corners',false,'Requires verified provider odds and settlement coverage.'),
('total_cards','Total cards',false,'Requires verified provider odds and settlement coverage.'),
('first_team_score','First team to score',false,'Requires verified provider odds and settlement coverage.'),
('anytime_goalscorer','Anytime goalscorer',false,'Requires verified provider odds and settlement coverage.'),
('player_assists','Player assists',false,'Requires verified provider odds and settlement coverage.')
on conflict(market_code) do nothing;
alter table app_private.yarnhub_football_providers enable row level security;
alter table app_private.yarnhub_football_competitions enable row level security;
alter table app_private.yarnhub_football_teams enable row level security;
alter table app_private.yarnhub_football_fixtures enable row level security;
alter table app_private.yarnhub_football_fixture_events enable row level security;
alter table app_private.yarnhub_football_market_catalog enable row level security;
revoke all on app_private.yarnhub_football_providers,app_private.yarnhub_football_competitions,app_private.yarnhub_football_teams,
 app_private.yarnhub_football_fixtures,app_private.yarnhub_football_fixture_events,app_private.yarnhub_football_market_catalog
 from public,anon,authenticated;

create or replace function public.yarnhub_owner_football_status()
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_result jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select jsonb_build_object('arena_enabled',s.football_arena_enabled,'private_test_only',s.football_arena_private_test_only,
 'provider',coalesce((select jsonb_build_object('provider_key',p.provider_key,'display_name',p.display_name,'enabled',p.enabled,
 'last_sync_at',p.last_sync_at,'last_sync_status',p.last_sync_status,'last_sync_message',p.last_sync_message,'last_http_status',p.last_http_status)
 from app_private.yarnhub_football_providers p where p.provider_key='sportmonks'),'{}'::jsonb),
 'fixture_count',(select count(*) from app_private.yarnhub_football_fixtures),
 'pending_count',(select count(*) from app_private.yarnhub_football_fixtures where not is_approved),
 'approved_count',(select count(*) from app_private.yarnhub_football_fixtures where is_approved),
 'live_count',(select count(*) from app_private.yarnhub_football_fixtures where is_live),
 'market_count',(select count(*) from app_private.yarnhub_football_market_catalog),
 'enabled_market_count',(select count(*) from app_private.yarnhub_football_market_catalog where enabled)) into v_result
 from app_private.yarnhub_economy_settings s where s.id=1;
 return v_result;
end; $$;

create or replace function public.yarnhub_owner_football_fixtures(p_limit integer default 100)
returns table(id uuid,provider_key text,external_id bigint,competition_name text,home_team_name text,away_team_name text,
 starts_at timestamptz,match_status text,home_score integer,away_score integer,is_live boolean,is_approved boolean,
 is_suspended boolean,is_manual boolean,provider_has_odds boolean)
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_limit<1 or p_limit>300 then raise exception 'Invalid fixture limit'; end if;
 return query select f.id,f.provider_key,f.external_id,f.competition_name,f.home_team_name,f.away_team_name,f.starts_at,
 f.match_status,f.home_score,f.away_score,f.is_live,f.is_approved,f.is_suspended,f.is_manual,f.provider_has_odds
 from app_private.yarnhub_football_fixtures f order by f.starts_at desc limit p_limit;
end; $$;

create or replace function public.yarnhub_owner_import_football_fixtures(p_provider_key text,p_fixtures jsonb,p_http_status integer default 200)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_item jsonb;v_count integer:=0;v_external_id bigint;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_provider_key not in('sportmonks') or jsonb_typeof(p_fixtures)<>'array' or jsonb_array_length(p_fixtures)>500 then raise exception 'Invalid provider fixture payload'; end if;
 for v_item in select value from jsonb_array_elements(p_fixtures) loop
  v_external_id:=nullif(v_item->>'external_id','')::bigint;
  if v_external_id is null or nullif(trim(v_item->>'home_team_name'),'') is null or nullif(trim(v_item->>'away_team_name'),'') is null or nullif(v_item->>'starts_at','') is null then continue; end if;
  insert into app_private.yarnhub_football_fixtures(provider_key,external_id,competition_external_id,competition_name,country_name,
   home_team_external_id,home_team_name,away_team_external_id,away_team_name,starts_at,provider_state_id,match_status,
   home_score,away_score,is_live,provider_has_odds,raw_data,synced_at,updated_at)
  values(p_provider_key,v_external_id,nullif(v_item->>'competition_external_id','')::bigint,nullif(v_item->>'competition_name',''),
   nullif(v_item->>'country_name',''),nullif(v_item->>'home_team_external_id','')::bigint,trim(v_item->>'home_team_name'),
   nullif(v_item->>'away_team_external_id','')::bigint,trim(v_item->>'away_team_name'),(v_item->>'starts_at')::timestamptz,
   nullif(v_item->>'provider_state_id','')::integer,coalesce(nullif(v_item->>'match_status',''),'scheduled'),
   nullif(v_item->>'home_score','')::integer,nullif(v_item->>'away_score','')::integer,coalesce((v_item->>'is_live')::boolean,false),
   coalesce((v_item->>'provider_has_odds')::boolean,false),coalesce(v_item->'raw_data','{}'::jsonb),now(),now())
  on conflict(provider_key,external_id) do update set competition_external_id=excluded.competition_external_id,
   competition_name=excluded.competition_name,country_name=excluded.country_name,home_team_external_id=excluded.home_team_external_id,
   home_team_name=excluded.home_team_name,away_team_external_id=excluded.away_team_external_id,away_team_name=excluded.away_team_name,
   starts_at=excluded.starts_at,provider_state_id=excluded.provider_state_id,match_status=excluded.match_status,
   home_score=excluded.home_score,away_score=excluded.away_score,is_live=excluded.is_live,provider_has_odds=excluded.provider_has_odds,
   raw_data=excluded.raw_data,synced_at=now(),updated_at=now()
  where app_private.yarnhub_football_fixtures.is_manual=false;
  v_count:=v_count+1;
 end loop;
 update app_private.yarnhub_football_providers set last_sync_at=now(),last_sync_status='success',
 last_sync_message='Imported or refreshed '||v_count||' fixture records.',last_http_status=p_http_status,updated_at=now()
 where provider_key=p_provider_key;
 return jsonb_build_object('success',true,'imported',v_count);
end; $$;

create or replace function public.yarnhub_owner_football_provider_error(p_provider_key text,p_status text,p_message text,p_http_status integer default null)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_provider_key not in('sportmonks') or p_status not in('not_configured','error','rate_limited') then raise exception 'Invalid provider status'; end if;
 update app_private.yarnhub_football_providers set last_sync_status=p_status,last_sync_message=left(coalesce(p_message,'Provider request failed'),500),
 last_http_status=p_http_status,last_sync_at=case when p_status='not_configured' then last_sync_at else now() end,updated_at=now()
 where provider_key=p_provider_key;
 return jsonb_build_object('success',true);
end; $$;

create or replace function public.yarnhub_owner_football_set_fixture(p_fixture_id uuid,p_approved boolean,p_suspended boolean,p_reason text default '')
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_before jsonb;v_after jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_fixture_id is null or p_approved is null or p_suspended is null or char_length(trim(coalesce(p_reason,'')))<3 then raise exception 'Fixture, controls and a reason of at least 3 characters are required'; end if;
 select jsonb_build_object('approved',is_approved,'suspended',is_suspended) into v_before from app_private.yarnhub_football_fixtures where id=p_fixture_id for update;
 if not found then raise exception 'Fixture not found'; end if;
 update app_private.yarnhub_football_fixtures set is_approved=p_approved,is_suspended=p_suspended,updated_by=auth.uid(),updated_at=now() where id=p_fixture_id;
 select jsonb_build_object('approved',is_approved,'suspended',is_suspended) into v_after from app_private.yarnhub_football_fixtures where id=p_fixture_id;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,before_state,after_state)
 values(auth.uid(),'football_fixture_control',trim(p_reason),v_before,v_after);
 return jsonb_build_object('success',true,'approved',p_approved,'suspended',p_suspended);
end; $$;

create or replace function public.yarnhub_owner_football_add_manual_fixture(p_competition_name text,p_home_team_name text,
 p_away_team_name text,p_starts_at timestamptz,p_country_name text default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if char_length(trim(coalesce(p_competition_name,'')))<2 or char_length(trim(coalesce(p_home_team_name,'')))<2
 or char_length(trim(coalesce(p_away_team_name,'')))<2 or p_home_team_name=p_away_team_name or p_starts_at is null then
 raise exception 'Enter a competition, two different teams and a valid kickoff time'; end if;
 insert into app_private.yarnhub_football_fixtures(provider_key,competition_name,country_name,home_team_name,away_team_name,starts_at,is_manual,is_approved,created_by,updated_by)
 values('sportmonks',trim(p_competition_name),nullif(trim(coalesce(p_country_name,'')),''),trim(p_home_team_name),trim(p_away_team_name),p_starts_at,true,false,auth.uid(),auth.uid())
 returning id into v_id;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,after_state)
 values(auth.uid(),'football_manual_fixture_added','Owner manually added a private test fixture.',jsonb_build_object('fixture_id',v_id,'home',p_home_team_name,'away',p_away_team_name,'starts_at',p_starts_at));
 return v_id;
end; $$;

revoke all on function public.yarnhub_owner_football_status() from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_fixtures(integer) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_import_football_fixtures(text,jsonb,integer) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_provider_error(text,text,text,integer) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_set_fixture(uuid,boolean,boolean,text) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_add_manual_fixture(text,text,text,timestamptz,text) from public,anon,authenticated;
grant execute on function public.yarnhub_owner_football_status() to authenticated;
grant execute on function public.yarnhub_owner_football_fixtures(integer) to authenticated;
grant execute on function public.yarnhub_owner_import_football_fixtures(text,jsonb,integer) to authenticated;
grant execute on function public.yarnhub_owner_football_provider_error(text,text,text,integer) to authenticated;
grant execute on function public.yarnhub_owner_football_set_fixture(uuid,boolean,boolean,text) to authenticated;
grant execute on function public.yarnhub_owner_football_add_manual_fixture(text,text,text,timestamptz,text) to authenticated;
commit;