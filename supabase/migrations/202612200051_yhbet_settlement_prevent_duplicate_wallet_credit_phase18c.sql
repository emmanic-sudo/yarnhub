-- Phase 18C: guard automatic member settlement against duplicate YC credits.
-- The bet row is locked during settlement. In addition, check the unique wallet
-- ledger source key before changing the wallet balance. This protects retries
-- and repairs where a payout ledger entry already exists.
do $migration$
declare
 v_def text;
 v_old text;
 v_new text;
begin
 v_def:=pg_get_functiondef('public.yarnhub_provider_cron_settle(text)'::regprocedure);
 v_old:=$old$
   if v_paid>0 then
    select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=b.user_id for update;
    if not found then raise exception 'Member YC wallet missing for bet %',b.bet_reference; end if;
    update app_private.yarnhub_bonus_wallets set balance=balance+v_paid,updated_at=now()
     where user_id=b.user_id returning * into v_wallet;
    insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,
     balance_after,reference_id,metadata)
    values(b.user_id,'yarnhub_coins',v_paid,case when v_status='void' then 'bet_void_refund' else 'bet_return' end,
     'YHbet','yhbet-settle:'||b.id::text,v_wallet.balance,b.id,
     jsonb_build_object('bet_reference',b.bet_reference,'settlement_status',v_status))
    on conflict(user_id,currency,source_key) do nothing;
   end if;
$old$;
 v_new:=$new$
   if v_paid>0 then
    if not exists(
     select 1 from app_private.yarnhub_wallet_transactions
     where user_id=b.user_id and currency='yarnhub_coins'
      and source_key='yhbet-settle:'||b.id::text
    ) then
     select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=b.user_id for update;
     if not found then raise exception 'Member YC wallet missing for bet %',b.bet_reference; end if;
     update app_private.yarnhub_bonus_wallets set balance=balance+v_paid,updated_at=now()
      where user_id=b.user_id returning * into v_wallet;
     insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,
      balance_after,reference_id,metadata)
     values(b.user_id,'yarnhub_coins',v_paid,case when v_status='void' then 'bet_void_refund' else 'bet_return' end,
      'YHbet','yhbet-settle:'||b.id::text,v_wallet.balance,b.id,
      jsonb_build_object('bet_reference',b.bet_reference,'settlement_status',v_status));
    end if;
   end if;
$new$;
 if position(v_old in v_def)=0 then
  raise exception 'Expected settlement payout block not found; no changes applied';
 end if;
 v_def:=replace(v_def,v_old,v_new);
 execute v_def;
end
$migration$;
