create or replace function public.yarnhub_owner_football_test_cashout_calculate(p_bet_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare b app_private.yarnhub_football_test_bets%rowtype; v_count integer; v_fresh integer; v_current_odds numeric; v_offer bigint; v_bad integer;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select * into b from app_private.yarnhub_football_test_bets where id=p_bet_id;
 if not found or b.status<>'open' then return jsonb_build_object('available',false,'reason','Bet is not open'); end if;
 if b.bet_type='bet_builder' then return jsonb_build_object('available',false,'reason','Bet Builder Cash Out is disabled until correlated-market pricing is supported'); end if;
 select count(*),count(*) filter(where l.settlement_result<>'pending'),
 count(*) filter(where not f.is_approved or f.is_suspended or f.result_status<>'awaiting'
   or not f.provider_has_odds or not (f.is_live or f.starts_at>now())
   or m.status<>'open' or not m.provider_verified or m.odds_source<>'provider')
 into v_count,v_bad,v_fresh
 from app_private.yarnhub_football_test_bet_legs l
 join app_private.yarnhub_football_fixtures f on f.id=l.fixture_id
 join app_private.yarnhub_football_markets m on m.id=l.market_id
 where l.bet_id=p_bet_id;
 if v_count=0 or v_bad>0 then return jsonb_build_object('available',false,'reason','One or more selections are not eligible for Cash Out'); end if;
 with latest as (
  select distinct on(s.selection_id) s.selection_id,s.decimal_odds,s.provider_observed_at
  from app_private.yarnhub_football_live_odds_snapshots s
  join app_private.yarnhub_football_test_bet_legs l on l.selection_id=s.selection_id and l.bet_id=p_bet_id
  order by s.selection_id,s.provider_observed_at desc,s.received_at desc
 ), joined as (
  select l.id,latest.decimal_odds,latest.provider_observed_at
  from app_private.yarnhub_football_test_bet_legs l left join latest on latest.selection_id=l.selection_id
  where l.bet_id=p_bet_id
 )
 select count(*) filter(where decimal_odds is not null and provider_observed_at>=now()-interval '30 seconds' and provider_observed_at<=now()+interval '5 seconds'),
 count(*) filter(where decimal_odds is null or provider_observed_at<now()-interval '30 seconds' or provider_observed_at>now()+interval '5 seconds'),
 exp(sum(ln(case when decimal_odds is not null and provider_observed_at>=now()-interval '30 seconds' and provider_observed_at<=now()+interval '5 seconds' then decimal_odds end)))
 into v_fresh,v_bad,v_current_odds from joined;
 if v_bad>0 or v_fresh<>v_count or v_current_odds is null or v_current_odds<=0 then return jsonb_build_object('available',false,'reason','Fresh provider odds are missing for one or more selections'); end if;
 v_offer:=least(b.potential_return_yc::bigint,greatest(0,floor((b.stake_yc*b.total_odds)/v_current_odds)::bigint));
 if v_offer<1 then return jsonb_build_object('available',false,'reason','Calculated Cash Out amount is below 1 YC'); end if;
 return jsonb_build_object('available',true,'bet_id',p_bet_id,'offer_yc',v_offer,'current_total_odds',round(v_current_odds,6),
  'accepted_total_odds',b.total_odds,'stake_yc',b.stake_yc,'expires_in_seconds',20,'pricing_source','fresh_provider_odds');
end;$function$;