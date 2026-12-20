-- YarnHub Phase 17C: Emmanic model odds in member fixture, quote and Cash Out APIs.
-- Model odds are accepted only when the latest published run is under 10 minutes old.
-- Emmanic model odds are pre-match only; in-play model markets are not exposed.
-- Existing provider-backed market validation remains intact.

CREATE OR REPLACE FUNCTION public.yarnhub_yhbet_fixtures(p_limit integer DEFAULT 100)
 RETURNS TABLE(fixture_id uuid, competition_name text, country_name text, home_team_name text, away_team_name text, starts_at timestamp with time zone, match_status text, home_score integer, away_score integer, is_live boolean, is_suspended boolean, markets jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null then raise exception 'Sign in is required to view YHbet.'; end if;
 return query
 select f.id,f.competition_name,f.country_name,f.home_team_name,f.away_team_name,f.starts_at,f.match_status,
  f.home_score,f.away_score,f.is_live,f.is_suspended,
  coalesce((
   select jsonb_agg(jsonb_build_object('market_id',z.market_id,'market_code',z.market_code,'market_label',z.market_label,
    'odds_source',z.odds_source,'selections',z.selections) order by z.market_label)
   from (
    select m.id market_id,m.market_code,m.market_label,m.odds_source,
     jsonb_agg(jsonb_build_object('selection_id',s.id,'selection_key',s.selection_key,
      'selection_label',s.selection_label,'decimal_odds',s.offered_decimal_odds) order by s.selection_label) selections
    from app_private.yarnhub_football_markets m
    join app_private.yarnhub_football_market_selections s on s.market_id=m.id and s.is_active and s.offered_decimal_odds>1
    where m.fixture_id=f.id and m.status='open' and not f.is_suspended
     and exists(select 1 from app_private.yarnhub_football_market_catalog c where c.market_code=m.market_code and c.enabled)
     and (
      (m.odds_source='emmanic_model' and not f.is_live and f.match_status in ('scheduled','not_started') and f.starts_at>now()
       and exists(select 1 from app_private.yarnhub_football_emmanic_model_runs mr where mr.fixture_id=f.id and mr.status='published'
        and mr.generated_at>=now()-interval '10 minutes' and s.provider_selection_id like 'emmanic:'||mr.id::text||':%'))
      or
      (m.odds_source='provider' and m.provider_verified and exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
       where q.fixture_id=f.id and q.provider_key=f.provider_key
        and q.external_market_id::text||':'||coalesce(q.bookmaker_id::text,'unknown')||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
        and (q.external_odds_id::text=s.provider_selection_id or q.id::text=s.provider_selection_id)
        and q.decimal_odds=s.provider_decimal_odds and not q.is_suspended and not q.is_stopped
        and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
        and q.received_at>=now()-case when f.is_live then interval '30 seconds' else interval '5 minutes' end
        and q.received_at<=now()+interval '5 seconds'
        and (q.provider_updated_at is null or q.provider_updated_at>=now()-case when f.is_live then interval '60 seconds' else interval '5 minutes' end)))
     )
    group by m.id,m.market_code,m.market_label,m.odds_source
   ) z
  ),'[]'::jsonb)
 from app_private.yarnhub_football_fixtures f
 where f.is_approved=true
 order by f.is_live desc,f.starts_at asc
 limit greatest(1,least(coalesce(p_limit,100),200));
end;$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_yhbet_quote(p_bet_type text, p_stake_yc bigint, p_selection_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 v_invalid := (select count(*) from unnest(p_selection_ids) x
 left join app_private.yarnhub_football_market_selections s on s.id=x
 left join app_private.yarnhub_football_markets m on m.id=s.market_id
 left join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id
 where s.id is null or not s.is_active or s.offered_decimal_odds is null or s.offered_decimal_odds<=1
  or m.status<>'open' or m.odds_source not in ('provider','emmanic_model')
  or not exists(select 1 from app_private.yarnhub_football_market_catalog c where c.market_code=m.market_code and c.enabled)
  or not f.is_approved or f.is_suspended or f.result_status<>'awaiting'
  or (m.odds_source='provider' and (not m.provider_verified or not exists(
   select 1 from app_private.yarnhub_football_provider_odds_feed q
   where q.fixture_id=f.id and q.provider_key=f.provider_key
    and q.external_market_id::text||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
    and (q.external_odds_id::text=s.provider_selection_id or q.id::text=s.provider_selection_id)
    and q.decimal_odds=s.provider_decimal_odds and not q.is_suspended and not q.is_stopped
    and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
    and q.received_at>=now()-case when f.is_live then interval '30 seconds' else interval '5 minutes' end
    and q.received_at<=now()+interval '5 seconds'
    and (q.provider_updated_at is null or q.provider_updated_at>=now()-case when f.is_live then interval '60 seconds' else interval '5 minutes' end))))
  or (m.odds_source='emmanic_model' and (f.is_live or f.match_status not in ('scheduled','not_started') or f.starts_at<=now()
   or not exists(select 1 from app_private.yarnhub_football_emmanic_model_runs mr
    where mr.fixture_id=f.id and mr.status='published' and mr.generated_at>=now()-interval '10 minutes'
     and s.provider_selection_id like 'emmanic:'||mr.id::text||':%'))));
 if v_invalid>0 then raise exception 'One or more selections are unavailable, suspended or have stale odds. Refresh your bet slip.'; end if;
 select count(distinct m.fixture_id),count(distinct m.id),coalesce(exp(sum(ln(s.offered_decimal_odds))),1),
  jsonb_agg(jsonb_build_object('selection_id',s.id,'selection',s.selection_label,'market',m.market_label,
   'fixture',f.home_team_name||' vs '||f.away_team_name,'fixture_id',f.id,'market_id',m.id,
   'odds',s.offered_decimal_odds,'odds_source',m.odds_source) order by f.starts_at,m.market_label,s.selection_label)
 into v_fixture_count,v_market_count,v_total,v_selections
 from unnest(p_selection_ids) x join app_private.yarnhub_football_market_selections s on s.id=x
 join app_private.yarnhub_football_markets m on m.id=s.market_id
 join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id;
 if p_bet_type='bet_builder' then
  if v_fixture_count<>1 or v_market_count<>v_count then raise exception 'Bet Builder selections must be from one match and different markets'; end if;
  v_conflict:=app_private.yarnhub_football_builder_conflict(p_selection_ids);
  if v_conflict is not null then raise exception '%',v_conflict; end if;
 end if;
 if p_bet_type='accumulator' and v_fixture_count<>v_count then raise exception 'Accumulator must use one selection per match; use Bet Builder for same-match combinations'; end if;
 v_total:=round(v_total,6);v_return:=round(p_stake_yc*v_total,0);
 if v_return>v_settings.football_max_payout_yc then raise exception 'Potential return exceeds the % YC limit',v_settings.football_max_payout_yc; end if;
 select balance into v_balance from app_private.yarnhub_bonus_wallets where user_id=auth.uid();
 return jsonb_build_object('valid',true,'bet_type',p_bet_type,'stake_yc',p_stake_yc,'total_odds',v_total,
  'potential_return_yc',v_return,'potential_profit_yc',v_return-p_stake_yc,'wallet_balance_yc',coalesce(v_balance,0),
  'sufficient_balance',coalesce(v_balance,0)>=p_stake_yc,'selection_count',v_count,
  'selections',coalesce(v_selections,'[]'::jsonb),'margin_percent',v_settings.football_bookmaker_margin_percent);
end;$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_yhbet_cashout_offer(p_bet_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid:=auth.uid();b app_private.yarnhub_football_member_bets%rowtype;
 v_leg_count integer;v_valid_count integer;v_current_odds numeric;v_offer bigint;
begin
 if v_user is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 select * into b from app_private.yarnhub_football_member_bets where id=p_bet_id and user_id=v_user for update;
 if not found or b.status<>'open' then raise exception 'Only your open bets can request Cash Out.'; end if;
 if b.bet_type='bet_builder' then raise exception 'Cash Out is unavailable for Bet Builder at this stage.'; end if;
 select count(*),count(*) filter(where m.status='open' and s.is_active and s.offered_decimal_odds>1 and not f.is_suspended
  and (
   (m.odds_source='provider' and m.provider_verified and exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
    where q.fixture_id=f.id and q.provider_key=f.provider_key
     and q.external_market_id::text||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
     and (q.external_odds_id::text=s.provider_selection_id or q.id::text=s.provider_selection_id)
     and q.decimal_odds=s.provider_decimal_odds and not q.is_suspended and not q.is_stopped
     and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
     and q.received_at>=now()-case when f.is_live then interval '30 seconds' else interval '5 minutes' end
     and q.received_at<=now()+interval '5 seconds'
     and (q.provider_updated_at is null or q.provider_updated_at>=now()-case when f.is_live then interval '60 seconds' else interval '5 minutes' end)))
   or
   (m.odds_source='emmanic_model' and not f.is_live and f.match_status in ('scheduled','not_started') and f.starts_at>now()
    and exists(select 1 from app_private.yarnhub_football_emmanic_model_runs mr
     where mr.fixture_id=f.id and mr.status='published' and mr.generated_at>=now()-interval '10 minutes'
      and s.provider_selection_id like 'emmanic:'||mr.id::text||':%'))
  )
  and ((f.is_live and f.match_status in ('live','half_time','extra_time','penalties'))
    or (not f.is_live and f.match_status in ('scheduled','not_started') and f.starts_at>now())))
 into v_leg_count,v_valid_count
 from app_private.yarnhub_football_member_bet_legs l
 join app_private.yarnhub_football_markets m on m.id=l.market_id
 join app_private.yarnhub_football_market_selections s on s.id=l.selection_id
 join app_private.yarnhub_football_fixtures f on f.id=l.fixture_id
 where l.bet_id=b.id and l.settlement_result='pending';
 if v_leg_count=0 or v_leg_count<>v_valid_count then
  update app_private.yarnhub_football_member_bets set cashout_offer_yc=null,cashout_offer_expires_at=null,cashout_updated_at=now() where id=b.id;
  return jsonb_build_object('available',false,'reason','Current prices are missing, stale, suspended or the match has started.');
 end if;
 select exp(sum(ln(s.offered_decimal_odds))) into v_current_odds
 from app_private.yarnhub_football_member_bet_legs l
 join app_private.yarnhub_football_market_selections s on s.id=l.selection_id
 where l.bet_id=b.id and l.settlement_result='pending';
 if v_current_odds is null or v_current_odds<=1 then return jsonb_build_object('available',false,'reason','Current odds are not reliable.'); end if;
 v_offer:=least(b.potential_return_yc,greatest(0,floor(b.stake_yc*b.total_odds/v_current_odds)::bigint));
 if v_offer<1 then return jsonb_build_object('available',false,'reason','No positive Cash Out offer is currently available.'); end if;
 update app_private.yarnhub_football_member_bets set cashout_offer_yc=v_offer,cashout_offer_expires_at=now()+interval '20 seconds',cashout_updated_at=now() where id=b.id;
 if exists(select 1 from app_private.yarnhub_football_notification_preferences where user_id=v_user and cashout_available) then
  insert into app_private.yarnhub_football_notification_outbox(user_id,notification_type,title,body,dedupe_key,payload)
  values(v_user,'cashout_available','Cash Out available','A Cash Out offer is available for bet '||b.bet_reference||': '||v_offer||' YC.',
   'yhbet-cashout:'||b.id::text||':'||v_offer::text||':'||floor(extract(epoch from now())/60)::bigint,
   jsonb_build_object('bet_id',b.id,'offer_yc',v_offer)) on conflict(dedupe_key) do nothing;
 end if;
 return jsonb_build_object('available',true,'offer_yc',v_offer,'expires_at',now()+interval '20 seconds');
end;$function$
;
