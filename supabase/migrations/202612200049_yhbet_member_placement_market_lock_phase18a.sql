-- Phase 18A: lock selected fixtures, markets and selections during member bet placement.
-- This prevents provider/model odds updates or suspension changes racing the final quote.

create or replace function public.yarnhub_yhbet_place(
 p_bet_type text,
 p_stake_yc bigint,
 p_selection_ids uuid[],
 p_idempotency_key text,
 p_expected_total_odds numeric
)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
 v_user uuid:=auth.uid();
 v_quote jsonb;
 v_wallet app_private.yarnhub_bonus_wallets%rowtype;
 v_bet_id uuid;
 v_ref text;
 v_total numeric;
 v_return bigint;
 v_leg record;
 v_existing app_private.yarnhub_football_member_bets%rowtype;
begin
 if v_user is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 if p_idempotency_key is null or length(trim(p_idempotency_key)) not between 8 and 100 then
  raise exception 'A unique idempotency key is required';
 end if;
 if p_expected_total_odds is null or p_expected_total_odds<=1 then
  raise exception 'Preview the bet slip before placing it';
 end if;
 select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=v_user for update;
 if not found then raise exception 'YC wallet not found'; end if;
 select * into v_existing from app_private.yarnhub_football_member_bets
 where user_id=v_user and idempotency_key=trim(p_idempotency_key);
 if found then
  return jsonb_build_object('success',true,'duplicate_request',true,'bet_id',v_existing.id,
   'bet_reference',v_existing.bet_reference,'status',v_existing.status,'stake_yc',v_existing.stake_yc,
   'total_odds',v_existing.total_odds,'potential_return_yc',v_existing.potential_return_yc);
 end if;
 if v_wallet.wallet_frozen then raise exception 'Your YC wallet is temporarily frozen. Contact YarnHub support.'; end if;
 perform 1
 from unnest(p_selection_ids) x
 join app_private.yarnhub_football_market_selections s on s.id=x
 join app_private.yarnhub_football_markets m on m.id=s.market_id
 join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id
 order by s.id
 for share of s,m,f;
 v_quote:=public.yarnhub_yhbet_quote(p_bet_type,p_stake_yc,p_selection_ids);
 v_total:=(v_quote->>'total_odds')::numeric;
 if v_total<>round(p_expected_total_odds,6) then
  raise exception 'Odds changed since your preview. Refresh the bet slip and confirm the new odds.';
 end if;
 v_return:=(v_quote->>'potential_return_yc')::numeric;
 if v_wallet.balance<p_stake_yc then raise exception 'Insufficient YC balance'; end if;
 v_bet_id:=gen_random_uuid();
 v_ref:='YHB-'||to_char(now() at time zone 'UTC','YYYYMMDD')||'-'||upper(substr(replace(v_bet_id::text,'-',''),1,8));
 insert into app_private.yarnhub_football_member_bets(
  id,user_id,bet_reference,bet_type,stake_yc,total_odds,potential_return_yc,idempotency_key
 ) values(v_bet_id,v_user,v_ref,p_bet_type,p_stake_yc,v_total,v_return,trim(p_idempotency_key));
 update app_private.yarnhub_bonus_wallets set balance=balance-p_stake_yc,updated_at=now()
 where user_id=v_user returning * into v_wallet;
 insert into app_private.yarnhub_wallet_transactions(
  user_id,currency,amount,transaction_type,source,source_key,balance_after,reference_id,metadata
 ) values(v_user,'yarnhub_coins',-p_stake_yc,'bet_stake','YHbet','yhbet-stake:'||v_bet_id::text,
  v_wallet.balance,v_bet_id,jsonb_build_object('bet_reference',v_ref,'bet_type',p_bet_type,'total_odds',v_total));
 for v_leg in
  select s.id selection_id,s.selection_label,m.id market_id,m.market_label,m.fixture_id,
   f.home_team_name||' vs '||f.away_team_name fixture_label,s.offered_decimal_odds
  from unnest(p_selection_ids) x
  join app_private.yarnhub_football_market_selections s on s.id=x
  join app_private.yarnhub_football_markets m on m.id=s.market_id
  join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id
 loop
  insert into app_private.yarnhub_football_member_bet_legs(
   bet_id,fixture_id,market_id,selection_id,selection_label_snapshot,
   market_label_snapshot,fixture_label_snapshot,odds_snapshot
  ) values(v_bet_id,v_leg.fixture_id,v_leg.market_id,v_leg.selection_id,v_leg.selection_label,
   v_leg.market_label,v_leg.fixture_label,v_leg.offered_decimal_odds);
 end loop;
 insert into app_private.yarnhub_football_member_bet_audit(
  bet_id,user_id,action,reason,actor_id,before_state,after_state
 ) values(v_bet_id,v_user,'bet_placed','Member placed a YHbet slip.',v_user,
  jsonb_build_object('wallet_balance_yc',v_wallet.balance+p_stake_yc),
  jsonb_build_object('wallet_balance_yc',v_wallet.balance,'bet_reference',v_ref,
   'stake_yc',p_stake_yc,'total_odds',v_total));
 return jsonb_build_object('success',true,'duplicate_request',false,'bet_id',v_bet_id,
  'bet_reference',v_ref,'status','open','bet_type',p_bet_type,'stake_yc',p_stake_yc,
  'total_odds',v_total,'potential_return_yc',v_return,'wallet_balance_yc',v_wallet.balance);
end;
$function$;
revoke all on function public.yarnhub_yhbet_place(text,bigint,uuid[],text,numeric) from public,anon;
grant execute on function public.yarnhub_yhbet_place(text,bigint,uuid[],text,numeric) to authenticated;
