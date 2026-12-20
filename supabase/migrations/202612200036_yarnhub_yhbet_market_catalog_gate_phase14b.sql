-- YHbet Phase 14B follow-up: expose only enabled mapped markets and reject disabled market codes.
create or replace function public.yarnhub_yhbet_fixtures(p_limit integer default 100)
returns table(fixture_id uuid,competition_name text,country_name text,home_team_name text,away_team_name text,
 starts_at timestamptz,match_status text,home_score integer,away_score integer,is_live boolean,is_suspended boolean,markets jsonb)
language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'Sign in is required to view YHbet.'; end if;
 return query
 select f.id,f.competition_name,f.country_name,f.home_team_name,f.away_team_name,f.starts_at,f.match_status,
  f.home_score,f.away_score,f.is_live,f.is_suspended,
  coalesce((select jsonb_agg(jsonb_build_object('market_id',m.id,'market_code',m.market_code,'market_label',m.market_label,
   'selections',coalesce((select jsonb_agg(jsonb_build_object('selection_id',s.id,'selection_key',s.selection_key,
    'selection_label',s.selection_label,'decimal_odds',s.offered_decimal_odds) order by s.selection_label)
    from app_private.yarnhub_football_market_selections s where s.market_id=m.id and s.is_active and s.offered_decimal_odds>1
     and exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
      where q.fixture_id=f.id and q.provider_key=f.provider_key
       and q.external_market_id::text||':'||coalesce(q.bookmaker_id::text,'unknown')||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
       and (q.external_odds_id::text=s.provider_selection_id or q.id::text=s.provider_selection_id)
       and q.decimal_odds=s.provider_decimal_odds and not q.is_suspended and not q.is_stopped
       and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
       and q.received_at>=now()-interval '30 seconds'
       and (q.provider_updated_at is null or q.provider_updated_at>=now()-interval '60 seconds'))),'[]'::jsonb))
   order by m.market_label)
   from app_private.yarnhub_football_markets m where m.fixture_id=f.id and m.status='open'
    and m.provider_verified and m.odds_source='provider' and f.is_suspended=false
    and exists(select 1 from app_private.yarnhub_football_market_catalog c where c.market_code=m.market_code and c.enabled=true)
  ),'[]'::jsonb)
 from app_private.yarnhub_football_fixtures f where f.is_approved=true
 order by f.is_live desc,f.starts_at asc limit greatest(1,least(coalesce(p_limit,100),200));
end;$$;
revoke all on function public.yarnhub_yhbet_fixtures(integer) from public,anon;
grant execute on function public.yarnhub_yhbet_fixtures(integer) to authenticated;

create or replace function public.yarnhub_yhbet_quote(p_bet_type text,p_stake_yc bigint,p_selection_ids uuid[])
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_settings app_private.yarnhub_economy_settings%rowtype;v_count int;v_total numeric:=1;v_return numeric;
 v_fixture_count int;v_market_count int;v_selections jsonb;v_invalid int;v_conflict text;v_balance bigint;
begin
 if auth.uid() is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 select * into v_settings from app_private.yarnhub_economy_settings where id=1;
 if not found or not v_settings.football_arena_enabled or v_settings.football_arena_private_test_only then raise exception 'YHbet member wagering is not enabled yet.' using errcode='55000'; end if;
 if p_bet_type not in ('single','accumulator','bet_builder') then raise exception 'Unsupported bet type'; end if;
 if p_stake_yc is null or p_stake_yc<v_settings.football_min_stake_yc or p_stake_yc>v_settings.football_max_stake_yc then raise exception 'Stake must be between % and % YC',v_settings.football_min_stake_yc,v_settings.football_max_stake_yc; end if;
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
  or m.status<>'open' or m.odds_source<>'provider' or not m.provider_verified
  or not exists(select 1 from app_private.yarnhub_football_market_catalog c where c.market_code=m.market_code and c.enabled)
  or not f.is_approved or f.is_suspended or f.result_status<>'awaiting'
  or (not f.is_live and (f.match_status not in ('scheduled','not_started') or f.starts_at<=now()))
  or (f.is_live and f.match_status not in ('live','half_time','extra_time','penalties'))
  or not exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
   where q.fixture_id=f.id and q.provider_key=f.provider_key
    and q.external_market_id::text||':'||coalesce(q.bookmaker_id::text,'unknown')||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
    and (q.external_odds_id::text=s.provider_selection_id or q.id::text=s.provider_selection_id)
    and q.decimal_odds=s.provider_decimal_odds and not q.is_suspended and not q.is_stopped
    and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
    and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
    and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds')));
 if v_invalid>0 then raise exception 'One or more selections are unavailable or have stale provider odds.'; end if;
 select count(distinct m.fixture_id),count(distinct m.id),coalesce(exp(sum(ln(s.offered_decimal_odds))),1),
  jsonb_agg(jsonb_build_object('selection_id',s.id,'selection',s.selection_label,'market',m.market_label,
   'fixture',f.home_team_name||' vs '||f.away_team_name,'fixture_id',f.id,'market_id',m.id,'odds',s.offered_decimal_odds)
   order by f.starts_at,m.market_label,s.selection_label)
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
 select balance into v_balance from app_private.yarnhub_bonus_wallets where user_id=auth.uid();
 return jsonb_build_object('valid',true,'bet_type',p_bet_type,'stake_yc',p_stake_yc,'total_odds',v_total,
  'potential_return_yc',v_return,'potential_profit_yc',v_return-p_stake_yc,'wallet_balance_yc',coalesce(v_balance,0),
  'sufficient_balance',coalesce(v_balance,0)>=p_stake_yc,'selection_count',v_count,
  'selections',coalesce(v_selections,'[]'::jsonb),'margin_percent',v_settings.football_bookmaker_margin_percent);
end;$$;
revoke all on function public.yarnhub_yhbet_quote(text,bigint,uuid[]) from public,anon;
grant execute on function public.yarnhub_yhbet_quote(text,bigint,uuid[]) to authenticated;
