create or replace function public.yarnhub_owner_football_provider_feed(p_limit integer default 60)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_quotes jsonb;v_events jsonb;v_summary jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 p_limit:=greatest(1,least(coalesce(p_limit,60),150));
 select jsonb_build_object(
  'prematch_quotes',(select count(*) from app_private.yarnhub_football_provider_odds_feed where feed_type='pre_match'),
  'inplay_quotes',(select count(*) from app_private.yarnhub_football_provider_odds_feed where feed_type='inplay'),
  'events',(select count(*) from app_private.yarnhub_football_fixture_events),
  'fixtures_with_provider_odds',(select count(*) from app_private.yarnhub_football_fixtures where provider_has_odds)
 ) into v_summary;
 select coalesce(jsonb_agg(to_jsonb(q) order by q.received_at desc),'[]'::jsonb) into v_quotes
 from (
  select f.home_team_name,f.away_team_name,o.feed_type,o.market_name,o.selection_label,o.decimal_odds,
   o.bookmaker_name,o.is_suspended,o.is_stopped,o.received_at,o.provider_updated_at,o.external_market_id,o.external_odds_id
  from app_private.yarnhub_football_provider_odds_feed o
  join app_private.yarnhub_football_fixtures f on f.id=o.fixture_id
  order by o.received_at desc limit p_limit
 ) q;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]'::jsonb) into v_events
 from (
  select f.home_team_name,f.away_team_name,e.event_type,e.minute,e.extra_minute,e.team_name,e.player_name,e.detail,e.created_at
  from app_private.yarnhub_football_fixture_events e
  join app_private.yarnhub_football_fixtures f on f.id=e.fixture_id
  order by e.created_at desc limit least(p_limit,50)
 ) e;
 return jsonb_build_object('summary',v_summary,'quotes',v_quotes,'events',v_events);
end;$function$;
revoke all on function public.yarnhub_owner_football_provider_feed(integer) from public,anon;
grant execute on function public.yarnhub_owner_football_provider_feed(integer) to authenticated;