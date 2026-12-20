create or replace function public.yarnhub_yhbet_fixtures(p_limit integer default 100)
returns table (
  fixture_id uuid, competition_name text, country_name text, home_team_name text,
  away_team_name text, starts_at timestamptz, match_status text,
  home_score integer, away_score integer, is_live boolean, is_suspended boolean, markets jsonb
)
language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Sign in is required to view YHbet.'; end if;
  return query
  select f.id, f.competition_name, f.country_name, f.home_team_name, f.away_team_name,
    f.starts_at, f.match_status, f.home_score, f.away_score, f.is_live, f.is_suspended,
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
                and q.external_market_id::text=m.provider_market_id
                and q.decimal_odds=s.provider_decimal_odds
                and q.is_suspended=false and q.is_stopped=false
                and q.received_at>=now()-interval '30 seconds'
                and (q.provider_updated_at is null or q.provider_updated_at>=now()-interval '60 seconds')
            )
        ),'[]'::jsonb)
      ) order by m.market_label)
      from app_private.yarnhub_football_markets m
      where m.fixture_id=f.id and m.status='open' and m.provider_verified=true
        and m.odds_source='provider' and f.is_suspended=false
        and exists (
          select 1 from app_private.yarnhub_football_provider_odds_feed q
          where q.fixture_id=f.id and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
            and q.received_at>=now()-interval '30 seconds'
        )
    ),'[]'::jsonb)
  from app_private.yarnhub_football_fixtures f
  where f.is_approved=true
  order by f.is_live desc,f.starts_at asc
  limit greatest(1,least(coalesce(p_limit,100),200));
end;
$$;
revoke all on function public.yarnhub_yhbet_fixtures(integer) from public,anon;
grant execute on function public.yarnhub_yhbet_fixtures(integer) to authenticated;
