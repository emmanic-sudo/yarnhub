-- YarnHub Football Arena Phase 10: live match state and in-play quote safeguards.
alter table app_private.yarnhub_football_fixtures
 add column if not exists last_provider_live_update_at timestamptz;

drop trigger if exists yarnhub_football_suspend_markets_live_transition on app_private.yarnhub_football_fixtures;
create or replace function app_private.yarnhub_football_suspend_markets_on_live_transition()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 if (new.is_live and not old.is_live)
    or (new.match_status in ('finished','postponed','cancelled','abandoned') and new.match_status is distinct from old.match_status) then
  update app_private.yarnhub_football_markets set status='suspended',updated_at=now(),updated_by=null,
   admin_reason=case when new.is_live then 'Automatically suspended at live match transition; Owner must review in-play pricing.'
    else 'Automatically suspended after provider match-state update; Owner review required.' end
  where fixture_id=new.id and status='open';
 end if;
 if new.match_status in ('finished','postponed','cancelled','abandoned') then new.is_suspended:=true; end if;
 if new.is_live then new.last_provider_live_update_at:=now(); end if;
 return new;
end;
$$;


CREATE OR REPLACE FUNCTION public.yarnhub_owner_football_refresh_live_market(p_market_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_market app_private.yarnhub_football_markets%rowtype;v_fixture app_private.yarnhub_football_fixtures%rowtype;
 v_margin numeric;v_updated integer:=0;v_missing integer:=0;v_feed app_private.yarnhub_football_provider_odds_feed%rowtype;
 v_selection record;v_external_market bigint;v_bookmaker text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if length(btrim(coalesce(p_reason,'')))<3 then raise exception 'A reason is required'; end if;
 select * into v_market from app_private.yarnhub_football_markets where id=p_market_id for update;
 if not found or v_market.odds_source<>'provider' or not v_market.provider_verified or v_market.provider_market_id is null then raise exception 'Provider-verified market not found'; end if;
 select * into v_fixture from app_private.yarnhub_football_fixtures where id=v_market.fixture_id for share;
 if not found or not v_fixture.is_approved or v_fixture.is_suspended or not v_fixture.is_live or v_fixture.match_status not in ('live','half_time','extra_time','penalties') then raise exception 'In-play refresh requires an approved, unsuspended live fixture'; end if;
 select football_bookmaker_margin_percent into v_margin from app_private.yarnhub_economy_settings where id=1;
 if v_margin is null or v_margin<0 or v_margin>=50 then raise exception 'Invalid bookmaker margin setting'; end if;
 v_external_market:=split_part(v_market.provider_market_id,':',1)::bigint;v_bookmaker:=split_part(v_market.provider_market_id,':',2);
 for v_selection in select * from app_private.yarnhub_football_market_selections where market_id=p_market_id and is_active for update loop
  select o.* into v_feed from app_private.yarnhub_football_provider_odds_feed o
  join app_private.yarnhub_football_provider_market_mappings mp on mp.provider_key=o.provider_key and mp.external_market_id=o.external_market_id and mp.mapping_status='approved'
  where o.fixture_id=v_market.fixture_id and o.provider_key='sportmonks' and o.feed_type='inplay'
   and o.external_market_id=v_external_market and coalesce(o.bookmaker_id::text,'unknown')=v_bookmaker
   and mp.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g')=v_selection.selection_key
   and not o.is_suspended and not o.is_stopped and o.decimal_odds>1 and o.decimal_odds<=10000
   and o.received_at>=now()-interval '30 seconds' and (o.provider_updated_at is null or o.provider_updated_at>=now()-interval '60 seconds')
  order by o.received_at desc limit 1;
  if not found then update app_private.yarnhub_football_market_selections set is_active=false,updated_at=now() where id=v_selection.id;v_missing:=v_missing+1;
  else update app_private.yarnhub_football_market_selections set provider_selection_id=coalesce(v_feed.external_odds_id::text,v_feed.id::text),provider_decimal_odds=v_feed.decimal_odds,
   offered_decimal_odds=round(1+(v_feed.decimal_odds-1)*(1-v_margin/100),4),updated_at=now() where id=v_selection.id;v_updated:=v_updated+1;
  end if;
 end loop;
 insert into app_private.yarnhub_football_test_bet_audit(action,reason,actor_id,after_state)
 values('provider_live_market_refreshed',btrim(p_reason),auth.uid(),jsonb_build_object('market_id',p_market_id,'updated_selections',v_updated,'missing_selections',v_missing,'market_status',v_market.status));
 return jsonb_build_object('success',true,'market_id',p_market_id,'updated_selections',v_updated,'missing_selections',v_missing,'market_status',v_market.status,'requires_owner_review',true);
end;
$function$


CREATE OR REPLACE FUNCTION public.yarnhub_owner_football_test_bet_quote(p_wallet_id uuid, p_bet_type text, p_stake_yc bigint, p_selection_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_settings app_private.yarnhub_economy_settings%rowtype;v_wallet app_private.yarnhub_football_test_wallets%rowtype;
 v_count integer;v_total numeric:=1;v_return numeric;v_fixture_count integer;v_market_count integer;v_selections jsonb;v_invalid integer;v_conflict text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_bet_type not in ('single','accumulator','bet_builder') then raise exception 'Unsupported bet type'; end if;
 if p_stake_yc is null then raise exception 'Enter a stake'; end if;
 select * into v_settings from app_private.yarnhub_economy_settings where id=1;
 if p_stake_yc<v_settings.football_min_stake_yc or p_stake_yc>v_settings.football_max_stake_yc then raise exception 'Stake must be between % and % YC',v_settings.football_min_stake_yc,v_settings.football_max_stake_yc; end if;
 if p_selection_ids is null or cardinality(p_selection_ids)=0 then raise exception 'Add at least one selection'; end if;
 v_count:=cardinality(p_selection_ids);
 if v_count>v_settings.football_max_accumulator_selections then raise exception 'Maximum selections is %',v_settings.football_max_accumulator_selections; end if;
 if (select count(distinct x) from unnest(p_selection_ids) x)<>v_count then raise exception 'Duplicate selections are not allowed'; end if;
 if p_bet_type='single' and v_count<>1 then raise exception 'A single bet must contain exactly one selection'; end if;
 if p_bet_type in ('accumulator','bet_builder') and v_count<2 then raise exception 'This bet type needs at least two selections'; end if;
 select count(*) into v_invalid from unnest(p_selection_ids) x
 left join app_private.yarnhub_football_market_selections s on s.id=x
 left join app_private.yarnhub_football_markets m on m.id=s.market_id
 left join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id
 where s.id is null or not s.is_active or s.offered_decimal_odds is null or s.offered_decimal_odds<=1
  or m.status<>'open' or not f.is_approved or f.is_suspended
  or (not f.is_live and (f.match_status not in ('scheduled','not_started') or f.starts_at<=now()))
  or (f.is_live and (f.match_status not in ('live','half_time','extra_time','penalties') or m.odds_source<>'provider' or not m.provider_verified))
  or (m.odds_source='provider' and not exists(
   select 1 from app_private.yarnhub_football_provider_odds_feed o
   where o.fixture_id=m.fixture_id and o.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
    and o.provider_key='sportmonks' and o.external_market_id=split_part(m.provider_market_id,':',1)::bigint
    and (o.external_odds_id::text=s.provider_selection_id or o.id::text=s.provider_selection_id)
    and o.decimal_odds=s.provider_decimal_odds and not o.is_suspended and not o.is_stopped
    and o.received_at>=now()-interval '30 seconds' and (o.provider_updated_at is null or o.provider_updated_at>=now()-interval '60 seconds')
  ));
 if v_invalid>0 then raise exception 'One or more selections are unavailable, suspended, started or have no valid fresh provider odds'; end if;
 select count(distinct m.fixture_id),count(distinct m.id),coalesce(exp(sum(ln(s.offered_decimal_odds))),1),
  jsonb_agg(jsonb_build_object('selection_id',s.id,'selection',s.selection_label,'market',m.market_label,'fixture',f.home_team_name||' vs '||f.away_team_name,'fixture_id',f.id,'market_id',m.id,'odds',s.offered_decimal_odds) order by f.starts_at,m.market_label,s.selection_label)
 into v_fixture_count,v_market_count,v_total,v_selections
 from unnest(p_selection_ids) x join app_private.yarnhub_football_market_selections s on s.id=x
 join app_private.yarnhub_football_markets m on m.id=s.market_id join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id;
 if p_bet_type='bet_builder' then
  if v_fixture_count<>1 or v_market_count<>v_count then raise exception 'Bet Builder selections must be from one match and different markets'; end if;
  v_conflict:=app_private.yarnhub_football_builder_conflict(p_selection_ids);if v_conflict is not null then raise exception '%',v_conflict; end if;
 end if;
 if p_bet_type='accumulator' and v_fixture_count<>v_count then raise exception 'Accumulator must use one selection per match; use Bet Builder for same-match combinations'; end if;
 v_total:=round(v_total,6);v_return:=round(p_stake_yc*v_total,0);
 if v_return>v_settings.football_max_payout_yc then raise exception 'Potential return exceeds the % YC limit',v_settings.football_max_payout_yc; end if;
 select * into v_wallet from app_private.yarnhub_football_test_wallets where id=p_wallet_id and is_active;
 if not found then raise exception 'Active test wallet not found'; end if;
 return jsonb_build_object('valid',true,'bet_type',p_bet_type,'stake_yc',p_stake_yc,'total_odds',v_total,'potential_return_yc',v_return,'potential_profit_yc',v_return-p_stake_yc,'wallet_balance_yc',v_wallet.balance_yc,'sufficient_balance',v_wallet.balance_yc>=p_stake_yc,'selection_count',v_count,'selections',coalesce(v_selections,'[]'::jsonb),'margin_percent',v_settings.football_bookmaker_margin_percent);
end;
$function$


CREATE OR REPLACE FUNCTION public.yarnhub_owner_import_football_fixtures(p_provider_key text, p_fixtures jsonb, p_http_status integer DEFAULT 200)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_item jsonb; v_count integer:=0; v_external_id bigint; v_provider text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if p_provider_key not in ('sportmonks') or jsonb_typeof(p_fixtures)<>'array' or jsonb_array_length(p_fixtures)>500 then
  raise exception 'Invalid provider fixture payload';
 end if;
 foreach v_item in array (select array_agg(value) from jsonb_array_elements(p_fixtures)) loop
  v_external_id:=nullif(v_item->>'external_id','')::bigint;
  if v_external_id is null or nullif(trim(v_item->>'home_team_name'),'') is null
     or nullif(trim(v_item->>'away_team_name'),'') is null or nullif(v_item->>'starts_at','') is null then
    continue;
  end if;
  insert into app_private.yarnhub_football_fixtures(
   provider_key,external_id,competition_external_id,competition_name,country_name,
   home_team_external_id,home_team_name,away_team_external_id,away_team_name,
   starts_at,provider_state_id,match_status,home_score,away_score,is_live,
   provider_has_odds,raw_data,synced_at,updated_at
  ) values (
   p_provider_key,v_external_id,nullif(v_item->>'competition_external_id','')::bigint,
   nullif(v_item->>'competition_name',''),nullif(v_item->>'country_name',''),
   nullif(v_item->>'home_team_external_id','')::bigint,trim(v_item->>'home_team_name'),
   nullif(v_item->>'away_team_external_id','')::bigint,trim(v_item->>'away_team_name'),
   (v_item->>'starts_at')::timestamptz,nullif(v_item->>'provider_state_id','')::integer,
   coalesce(nullif(v_item->>'match_status',''),'scheduled'),
   nullif(v_item->>'home_score','')::integer,nullif(v_item->>'away_score','')::integer,
   coalesce((v_item->>'is_live')::boolean,false),coalesce((v_item->>'provider_has_odds')::boolean,false),
   coalesce(v_item->'raw_data','{}'::jsonb),now(),now()
  )
  on conflict(provider_key,external_id) do update set
   competition_external_id=excluded.competition_external_id,competition_name=excluded.competition_name,
   country_name=excluded.country_name,home_team_external_id=excluded.home_team_external_id,
   home_team_name=excluded.home_team_name,away_team_external_id=excluded.away_team_external_id,
   away_team_name=excluded.away_team_name,starts_at=excluded.starts_at,
   provider_state_id=excluded.provider_state_id,match_status=excluded.match_status,
   home_score=excluded.home_score,away_score=excluded.away_score,is_live=excluded.is_live,
   provider_has_odds=excluded.provider_has_odds,raw_data=excluded.raw_data,synced_at=now(),updated_at=now()
  where app_private.yarnhub_football_fixtures.is_manual=false;
  v_count:=v_count+1;
 end loop;
 update app_private.yarnhub_football_providers
 set last_sync_at=now(),last_sync_status='success',last_sync_message='Imported or refreshed '||v_count||' fixture records.',last_http_status=p_http_status,updated_at=now()
 where provider_key=p_provider_key;
 return jsonb_build_object('success',true,'imported',v_count);
end; $function$

create trigger yarnhub_football_suspend_markets_live_transition
before update of is_live,match_status on app_private.yarnhub_football_fixtures
for each row execute function app_private.yarnhub_football_suspend_markets_on_live_transition();

revoke all on function public.yarnhub_owner_football_refresh_live_market(uuid,text) from public,anon;
grant execute on function public.yarnhub_owner_football_refresh_live_market(uuid,text) to authenticated;


CREATE OR REPLACE FUNCTION public.yarnhub_owner_football_live_centre(p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_rows jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_limit<1 or p_limit>100 then raise exception 'Invalid live match limit'; end if;
 select coalesce(jsonb_agg(x.item order by x.starts_at), '[]'::jsonb) into v_rows
 from (
  select f.starts_at,jsonb_build_object(
   'fixture_id',f.id,'competition',f.competition_name,'home_team',f.home_team_name,'away_team',f.away_team_name,
   'home_score',f.home_score,'away_score',f.away_score,'match_status',f.match_status,
   'provider_state_name',f.provider_state_name,'last_update',coalesce(f.last_provider_live_update_at,f.synced_at),
   'events',coalesce((select jsonb_agg(ev.item order by ev.sort_at desc) from (
    select coalesce(e.occurred_at,e.created_at) sort_at,
     jsonb_build_object('type',e.event_type,'minute',e.minute,'extra_minute',e.extra_minute,'team',e.team_name,'player',e.player_name,'detail',e.detail) item
    from app_private.yarnhub_football_fixture_events e where e.fixture_id=f.id
    order by coalesce(e.occurred_at,e.created_at) desc limit 12
   ) ev),'[]'::jsonb)
  ) item
  from app_private.yarnhub_football_fixtures f
  where f.is_approved and f.is_live and not f.is_suspended
  order by f.starts_at limit p_limit
 ) x;
 return jsonb_build_object('matches',v_rows,'count',jsonb_array_length(v_rows),'updated_at',now());
end;
$function$

revoke all on function public.yarnhub_owner_football_live_centre(integer) from public,anon;
grant execute on function public.yarnhub_owner_football_live_centre(integer) to authenticated;
