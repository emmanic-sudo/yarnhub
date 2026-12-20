create or replace function public.yarnhub_owner_import_football_fixtures(p_provider_key text,p_fixtures jsonb,p_http_status integer default 200)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_item jsonb;v_count integer:=0;v_external_id bigint;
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
   starts_at,provider_state_id,match_status,home_score,away_score,is_live,is_approved,
   provider_has_odds,raw_data,synced_at,updated_at
  ) values (
   p_provider_key,v_external_id,nullif(v_item->>'competition_external_id','')::bigint,
   nullif(v_item->>'competition_name',''),nullif(v_item->>'country_name',''),
   nullif(v_item->>'home_team_external_id','')::bigint,trim(v_item->>'home_team_name'),
   nullif(v_item->>'away_team_external_id','')::bigint,trim(v_item->>'away_team_name'),
   (v_item->>'starts_at')::timestamptz,nullif(v_item->>'provider_state_id','')::integer,
   coalesce(nullif(v_item->>'match_status',''),'scheduled'),
   nullif(v_item->>'home_score','')::integer,nullif(v_item->>'away_score','')::integer,
   coalesce((v_item->>'is_live')::boolean,false),true,
   coalesce((v_item->>'provider_has_odds')::boolean,false),
   coalesce(v_item->'raw_data','{}'::jsonb),now(),now()
  )
  on conflict(provider_key,external_id) do update set
   competition_external_id=excluded.competition_external_id,competition_name=excluded.competition_name,
   country_name=excluded.country_name,home_team_external_id=excluded.home_team_external_id,
   home_team_name=excluded.home_team_name,away_team_external_id=excluded.away_team_external_id,
   away_team_name=excluded.away_team_name,starts_at=excluded.starts_at,
   provider_state_id=excluded.provider_state_id,match_status=excluded.match_status,
   home_score=excluded.home_score,away_score=excluded.away_score,is_live=excluded.is_live,
   is_approved=true,provider_has_odds=excluded.provider_has_odds,
   raw_data=excluded.raw_data,synced_at=now(),updated_at=now()
  where app_private.yarnhub_football_fixtures.is_manual=false;
  v_count:=v_count+1;
 end loop;
 update app_private.yarnhub_football_providers
 set last_sync_at=now(),last_sync_status='success',
 last_sync_message='Imported or refreshed and automatically published '||v_count||' fixture records.',
 last_http_status=p_http_status,updated_at=now()
 where provider_key=p_provider_key;
 return jsonb_build_object('success',true,'imported',v_count,'auto_published',true);
end;$function$;

create or replace function public.yarnhub_yhbet_fixtures(p_limit integer default 100)
returns table (
 fixture_id uuid,competition_name text,country_name text,home_team_name text,away_team_name text,
 starts_at timestamptz,match_status text,home_score integer,away_score integer,is_live boolean,
 is_suspended boolean,markets jsonb
)
language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'Sign in is required to view YHbet.'; end if;
 return query
 select f.id,f.competition_name,f.country_name,f.home_team_name,f.away_team_name,
  f.starts_at,f.match_status,f.home_score,f.away_score,f.is_live,f.is_suspended,
  coalesce((
   select jsonb_agg(jsonb_build_object(
    'market_id',m.id,'market_code',m.market_code,'market_label',m.market_label,
    'selections',coalesce((
     select jsonb_agg(jsonb_build_object('selection_id',s.id,'selection_key',s.selection_key,
      'selection_label',s.selection_label,'decimal_odds',s.offered_decimal_odds) order by s.selection_label)
     from app_private.yarnhub_football_market_selections s
     where s.market_id=m.id and s.is_active=true and s.offered_decimal_odds>1
      and exists (
       select 1 from app_private.yarnhub_football_provider_odds_feed q
       where q.fixture_id=f.id and q.provider_key=f.provider_key
        and q.external_market_id::text||':'||coalesce(q.bookmaker_id::text,'unknown')||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
        and coalesce(q.external_odds_id::text,q.id::text)=s.provider_selection_id
        and q.decimal_odds=s.provider_decimal_odds and q.is_suspended=false and q.is_stopped=false
        and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
        and q.received_at>=now()-interval '30 seconds'
        and (q.provider_updated_at is null or q.provider_updated_at>=now()-interval '60 seconds')
      )
    ),'[]'::jsonb)
   ) order by m.market_label)
   from app_private.yarnhub_football_markets m
   where m.fixture_id=f.id and m.status='open' and m.provider_verified=true
    and m.odds_source='provider' and f.is_suspended=false
  ),'[]'::jsonb)
 from app_private.yarnhub_football_fixtures f
 where f.is_approved=true
 order by f.is_live desc,f.starts_at asc
 limit greatest(1,least(coalesce(p_limit,100),200));
end;
$$;
revoke all on function public.yarnhub_yhbet_fixtures(integer) from public,anon;
grant execute on function public.yarnhub_yhbet_fixtures(integer) to authenticated;
