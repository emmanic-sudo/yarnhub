create or replace function public.yarnhub_owner_football_provider_feed(p_limit integer default 60)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_quotes jsonb;v_events jsonb;v_summary jsonb;v_catalogue jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 p_limit:=greatest(1,least(coalesce(p_limit,60),150));
 select jsonb_build_object(
  'prematch_quotes',(select count(*) from app_private.yarnhub_football_provider_odds_feed where feed_type='pre_match'),
  'inplay_quotes',(select count(*) from app_private.yarnhub_football_provider_odds_feed where feed_type='inplay'),
  'events',(select count(*) from app_private.yarnhub_football_fixture_events),
  'provider_markets',(select count(*) from app_private.yarnhub_football_provider_market_catalog),
  'approved_market_mappings',(select count(*) from app_private.yarnhub_football_provider_market_mappings where mapping_status='approved'),
  'unmapped_provider_markets',(select count(*) from app_private.yarnhub_football_provider_market_catalog c left join app_private.yarnhub_football_provider_market_mappings m using(provider_key,external_market_id) where m.external_market_id is null)
 ) into v_summary;
 select coalesce(jsonb_agg(to_jsonb(q) order by q.received_at desc),'[]'::jsonb) into v_quotes from (
  select f.home_team_name,f.away_team_name,o.feed_type,o.market_name,o.selection_label,o.decimal_odds,o.total,
   o.bookmaker_name,o.is_suspended,o.is_stopped,o.received_at,o.provider_updated_at,o.external_market_id,o.external_odds_id,
   m.yarnhub_market_code,
   case when m.external_market_id is null then 'unmapped' else m.mapping_status end mapping_status,
   case when m.mapping_status='approved' then coalesce(
    m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g'),
    m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label||' '||coalesce(o.total,''))),'[^a-z0-9]+','','g')
   ) end mapped_selection_key
  from app_private.yarnhub_football_provider_odds_feed o
  join app_private.yarnhub_football_fixtures f on f.id=o.fixture_id
  left join app_private.yarnhub_football_provider_market_mappings m on m.provider_key=o.provider_key and m.external_market_id=o.external_market_id
  order by o.received_at desc limit p_limit
 ) q;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.discovered_at desc),'[]'::jsonb) into v_catalogue from (
  select c.external_market_id,c.market_name,c.developer_name,c.has_winning_calculations,c.discovered_at,
   m.yarnhub_market_code,m.selection_aliases,coalesce(m.mapping_status,'unmapped') mapping_status,m.admin_reason
  from app_private.yarnhub_football_provider_market_catalog c
  left join app_private.yarnhub_football_provider_market_mappings m using(provider_key,external_market_id)
  order by c.market_name,c.external_market_id limit 250
 ) e;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]'::jsonb) into v_events from (
  select f.home_team_name,f.away_team_name,e.event_type,e.minute,e.extra_minute,e.team_name,e.player_name,e.detail,e.created_at
  from app_private.yarnhub_football_fixture_events e join app_private.yarnhub_football_fixtures f on f.id=e.fixture_id
  order by e.created_at desc limit least(p_limit,50)
 ) e;
 return jsonb_build_object('summary',v_summary,'quotes',v_quotes,'events',v_events,'market_catalogue',v_catalogue);
end;$function$;