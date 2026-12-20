create table if not exists app_private.yarnhub_football_provider_odds_feed (
 id bigint generated always as identity primary key,
 fixture_id uuid not null references app_private.yarnhub_football_fixtures(id) on delete cascade,
 provider_key text not null,
 feed_type text not null check(feed_type in ('pre_match','inplay')),
 external_odds_id bigint,
 external_market_id bigint not null,
 bookmaker_id bigint,
 bookmaker_name text,
 market_name text,
 selection_label text not null,
 selection_name text,
 decimal_odds numeric(12,4) not null check(decimal_odds>1 and decimal_odds<=10000),
 total text,
 handicap text,
 is_suspended boolean not null default false,
 is_stopped boolean not null default false,
 provider_updated_at timestamptz,
 received_at timestamptz not null default now(),
 raw_data jsonb not null default '{}'::jsonb
);
create index if not exists yarnhub_provider_odds_fixture_latest_idx
 on app_private.yarnhub_football_provider_odds_feed(fixture_id,feed_type,received_at desc);
create index if not exists yarnhub_provider_odds_market_latest_idx
 on app_private.yarnhub_football_provider_odds_feed(provider_key,external_market_id,bookmaker_id,received_at desc);
alter table app_private.yarnhub_football_provider_odds_feed enable row level security;
revoke all on app_private.yarnhub_football_provider_odds_feed from public,anon,authenticated;

create or replace function public.yarnhub_owner_football_ingest_provider_details(
 p_external_fixture_id bigint,
 p_provider_key text,
 p_events jsonb default '[]'::jsonb,
 p_prematch_odds jsonb default '[]'::jsonb,
 p_inplay_odds jsonb default '[]'::jsonb
) returns jsonb
language plpgsql security definer set search_path=''
as $function$
declare f app_private.yarnhub_football_fixtures%rowtype;
 v_item jsonb;v_events integer:=0;v_pre integer:=0;v_live integer:=0;
 v_event_id bigint;v_odds_id bigint;v_market_id bigint;v_bookmaker_id bigint;v_price numeric;
 v_event_type text;v_minute integer;v_extra integer;v_updated timestamptz;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if p_provider_key is distinct from 'sportmonks' or p_external_fixture_id is null then raise exception 'Unsupported provider or fixture'; end if;
 if jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>500
  or jsonb_typeof(p_prematch_odds)<>'array' or jsonb_array_length(p_prematch_odds)>1500
  or jsonb_typeof(p_inplay_odds)<>'array' or jsonb_array_length(p_inplay_odds)>1500 then
  raise exception 'Provider details payload exceeds allowed limits';
 end if;
 select * into f from app_private.yarnhub_football_fixtures
 where provider_key=p_provider_key and external_id=p_external_fixture_id for update;
 if not found then raise exception 'Provider fixture has not been imported'; end if;

 for v_item in select value from jsonb_array_elements(p_events) loop
  v_event_id:=nullif(v_item->>'id','')::bigint;
  if v_event_id is null then continue; end if;
  v_event_type:=coalesce(nullif(v_item#>>'{type,name}',''),nullif(v_item->>'type_name',''),nullif(v_item->>'type_id',''),'event');
  v_minute:=coalesce(nullif(v_item->>'minute','')::integer,nullif(v_item#>>'{time,minute}','')::integer);
  v_extra:=coalesce(nullif(v_item->>'extra_minute','')::integer,nullif(v_item#>>'{time,extra}','')::integer);
  insert into app_private.yarnhub_football_fixture_events(
   fixture_id,provider_key,external_event_id,event_type,minute,extra_minute,
   team_name,player_name,detail,raw_data,occurred_at
  ) values (
   f.id,p_provider_key,v_event_id,v_event_type,v_minute,v_extra,
   coalesce(nullif(v_item#>>'{participant,name}',''),nullif(v_item->>'team_name','')),
   coalesce(nullif(v_item#>>'{player_name}',''),nullif(v_item#>>'{player,name}','')),
   coalesce(nullif(v_item->>'addition',''),nullif(v_item->>'info',''),nullif(v_item->>'comments','')),
   v_item,
   case when nullif(v_item->>'occurred_at','') is not null then (v_item->>'occurred_at')::timestamptz else null end
  )
  on conflict(provider_key,external_event_id) do update set
   fixture_id=excluded.fixture_id,event_type=excluded.event_type,minute=excluded.minute,
   extra_minute=excluded.extra_minute,team_name=excluded.team_name,player_name=excluded.player_name,
   detail=excluded.detail,raw_data=excluded.raw_data,occurred_at=coalesce(excluded.occurred_at,app_private.yarnhub_football_fixture_events.occurred_at);
  v_events:=v_events+1;
 end loop;

 foreach v_item in array array[]::jsonb[] loop null; end loop;
 for v_item in select value from jsonb_array_elements(p_prematch_odds) loop
  v_odds_id:=nullif(v_item->>'id','')::bigint;
  v_market_id:=nullif(v_item->>'market_id','')::bigint;
  v_bookmaker_id:=nullif(v_item->>'bookmaker_id','')::bigint;
  v_price:=nullif(v_item->>'value','')::numeric;
  if v_market_id is null or v_price is null or v_price<=1 or v_price>10000 or nullif(v_item->>'label','') is null then continue; end if;
  v_updated:=case when nullif(v_item->>'latest_bookmaker_update','') ~ '^[0-9]{4}-' then (v_item->>'latest_bookmaker_update')::timestamptz else null end;
  insert into app_private.yarnhub_football_provider_odds_feed(
   fixture_id,provider_key,feed_type,external_odds_id,external_market_id,bookmaker_id,
   bookmaker_name,market_name,selection_label,selection_name,decimal_odds,total,handicap,
   is_suspended,is_stopped,provider_updated_at,raw_data
  ) values (
   f.id,p_provider_key,'pre_match',v_odds_id,v_market_id,v_bookmaker_id,
   nullif(v_item#>>'{bookmaker,name}',''),coalesce(nullif(v_item#>>'{market,name}',''),nullif(v_item->>'market_description','')),
   v_item->>'label',nullif(v_item->>'name',''),v_price,nullif(v_item->>'total',''),nullif(v_item->>'handicap',''),
   coalesce((v_item->>'suspended')::boolean,false),coalesce((v_item->>'stopped')::boolean,false),v_updated,v_item
  );
  v_pre:=v_pre+1;
 end loop;
 for v_item in select value from jsonb_array_elements(p_inplay_odds) loop
  v_odds_id:=nullif(v_item->>'id','')::bigint;
  v_market_id:=nullif(v_item->>'market_id','')::bigint;
  v_bookmaker_id:=nullif(v_item->>'bookmaker_id','')::bigint;
  v_price:=nullif(v_item->>'value','')::numeric;
  if v_market_id is null or v_price is null or v_price<=1 or v_price>10000 or nullif(v_item->>'label','') is null then continue; end if;
  v_updated:=case when nullif(v_item->>'latest_bookmaker_update','') ~ '^[0-9]{4}-' then (v_item->>'latest_bookmaker_update')::timestamptz else null end;
  insert into app_private.yarnhub_football_provider_odds_feed(
   fixture_id,provider_key,feed_type,external_odds_id,external_market_id,bookmaker_id,
   bookmaker_name,market_name,selection_label,selection_name,decimal_odds,total,handicap,
   is_suspended,is_stopped,provider_updated_at,raw_data
  ) values (
   f.id,p_provider_key,'inplay',v_odds_id,v_market_id,v_bookmaker_id,
   nullif(v_item#>>'{bookmaker,name}',''),coalesce(nullif(v_item#>>'{market,name}',''),nullif(v_item->>'market_description','')),
   v_item->>'label',nullif(v_item->>'name',''),v_price,nullif(v_item->>'total',''),nullif(v_item->>'handicap',''),
   coalesce((v_item->>'suspended')::boolean,false),coalesce((v_item->>'stopped')::boolean,false),v_updated,v_item
  );
  v_live:=v_live+1;
 end loop;
 return jsonb_build_object('success',true,'fixture_id',f.id,'events_upserted',v_events,
  'prematch_quotes_staged',v_pre,'inplay_quotes_staged',v_live,
  'note','Provider quotes are staged for Owner review only; they are not bettable odds.');
end;
$function$;
revoke all on function public.yarnhub_owner_football_ingest_provider_details(bigint,text,jsonb,jsonb,jsonb) from public,anon;
grant execute on function public.yarnhub_owner_football_ingest_provider_details(bigint,text,jsonb,jsonb,jsonb) to authenticated;