drop function if exists public.yarnhub_owner_football_test_bet_place(uuid,text,bigint,uuid[],text);
create function public.yarnhub_owner_football_test_bet_place(
 p_wallet_id uuid, p_bet_type text, p_stake_yc bigint, p_selection_ids uuid[], p_idempotency_key text, p_expected_total_odds numeric
) returns jsonb
language plpgsql security definer set search_path=''
as $function$
declare
 v_quote jsonb;
 v_wallet app_private.yarnhub_football_test_wallets%rowtype;
 v_bet_id uuid;
 v_ref text;
 v_total numeric;
 v_return bigint;
 v_leg record;
 v_existing app_private.yarnhub_football_test_bets%rowtype;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if p_idempotency_key is null or length(trim(p_idempotency_key)) not between 8 and 100 then raise exception 'A unique idempotency key is required'; end if;
 if p_expected_total_odds is null or p_expected_total_odds<=1 then raise exception 'Preview the bet slip before placing it'; end if;
 select * into v_existing from app_private.yarnhub_football_test_bets
 where wallet_id=p_wallet_id and idempotency_key=trim(p_idempotency_key);
 if found then
  return jsonb_build_object('success',true,'duplicate_request',true,'bet_id',v_existing.id,
   'bet_reference',v_existing.bet_reference,'status',v_existing.status,'stake_yc',v_existing.stake_yc,
   'total_odds',v_existing.total_odds,'potential_return_yc',v_existing.potential_return_yc);
 end if;
 v_quote:=public.yarnhub_owner_football_test_bet_quote(p_wallet_id,p_bet_type,p_stake_yc,p_selection_ids);
 if coalesce((v_quote->>'valid')::boolean,false) is not true then raise exception 'Bet slip is not valid'; end if;
 v_total:=(v_quote->>'total_odds')::numeric;
 if v_total<>round(p_expected_total_odds,6) then raise exception 'Odds changed since your preview. Refresh the bet slip and confirm the new odds.'; end if;
 v_return:=(v_quote->>'potential_return_yc')::numeric;
 select * into v_wallet from app_private.yarnhub_football_test_wallets where id=p_wallet_id for update;
 if not found or not v_wallet.is_active then raise exception 'Active test wallet not found'; end if;
 if v_wallet.balance_yc<p_stake_yc then raise exception 'Insufficient test YC balance'; end if;
 v_bet_id:=gen_random_uuid();
 v_ref:='YHFA-'||to_char(now() at time zone 'UTC','YYYYMMDD')||'-'||upper(substr(replace(v_bet_id::text,'-',''),1,8));
 insert into app_private.yarnhub_football_test_bets(id,wallet_id,bet_reference,bet_type,stake_yc,total_odds,potential_return_yc,idempotency_key,created_by)
 values(v_bet_id,p_wallet_id,v_ref,p_bet_type,p_stake_yc,v_total,v_return,trim(p_idempotency_key),auth.uid());
 update app_private.yarnhub_football_test_wallets
 set balance_yc=balance_yc-p_stake_yc,updated_at=now() where id=p_wallet_id
 returning * into v_wallet;
 insert into app_private.yarnhub_football_test_wallet_ledger(wallet_id,amount_yc,balance_after_yc,entry_type,reference_id,idempotency_key,note,created_by)
 values(p_wallet_id,-p_stake_yc,v_wallet.balance_yc,'bet_stake',v_bet_id,'bet:'||v_bet_id::text,'Test bet stake · '||v_ref,auth.uid());
 for v_leg in
  select s.id selection_id,s.selection_label,m.id market_id,m.market_label,m.fixture_id,
    f.home_team_name||' vs '||f.away_team_name fixture_label,s.offered_decimal_odds
  from unnest(p_selection_ids) x
  join app_private.yarnhub_football_market_selections s on s.id=x
  join app_private.yarnhub_football_markets m on m.id=s.market_id
  join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id
 loop
  insert into app_private.yarnhub_football_test_bet_legs(bet_id,fixture_id,market_id,selection_id,selection_label_snapshot,market_label_snapshot,fixture_label_snapshot,odds_snapshot)
  values(v_bet_id,v_leg.fixture_id,v_leg.market_id,v_leg.selection_id,v_leg.selection_label,v_leg.market_label,v_leg.fixture_label,v_leg.offered_decimal_odds);
 end loop;
 insert into app_private.yarnhub_football_test_bet_audit(bet_id,wallet_id,action,reason,before_state,after_state,actor_id)
 values(v_bet_id,p_wallet_id,'test_bet_placed','Private test bet placement',
  jsonb_build_object('wallet_balance_yc',v_wallet.balance_yc+p_stake_yc),
  jsonb_build_object('wallet_balance_yc',v_wallet.balance_yc,'bet_reference',v_ref,'stake_yc',p_stake_yc,'total_odds',v_total),auth.uid());
 return jsonb_build_object('success',true,'duplicate_request',false,'bet_id',v_bet_id,'bet_reference',v_ref,
  'status','open','bet_type',p_bet_type,'stake_yc',p_stake_yc,'total_odds',v_total,
  'potential_return_yc',v_return,'wallet_balance_yc',v_wallet.balance_yc);
end;
$function$;
revoke all on function public.yarnhub_owner_football_test_bet_place(uuid,text,bigint,uuid[],text,numeric) from public,anon,authenticated;
grant execute on function public.yarnhub_owner_football_test_bet_place(uuid,text,bigint,uuid[],text,numeric) to authenticated;