begin;
create or replace function public.yarnhub_owner_economy_overview()
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_result jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select jsonb_build_object(
  'yc_circulation',coalesce((select sum(balance) from app_private.yarnhub_bonus_wallets),0),
  'yc_wallet_count',(select count(*) from app_private.yarnhub_bonus_wallets),
  'yc_earned_total',coalesce((select sum(amount) from app_private.yarnhub_wallet_transactions where currency in ('credits','yarnhub_coins') and amount>0 and transaction_type not in ('transfer_in','conversion_in')),0),
  'yc_spent_total',coalesce((select -sum(amount) from app_private.yarnhub_wallet_transactions where currency in ('credits','yarnhub_coins') and amount<0 and transaction_type<>'transfer_out'),0),
  'yc_fees_removed',coalesce((select -sum(amount) from app_private.yarnhub_wallet_transactions where currency in ('credits','yarnhub_coins') and transaction_type='transfer_fee' and amount<0),0),
  'yc_transfer_volume',coalesce((select sum(amount) from app_private.yarnhub_member_transfers where currency in ('credits','yarnhub_coins')),0),
  'gc_circulation',coalesce((select sum(balance) from app_private.yarnhub_gold_wallets),0),
  'gc_wallet_count',(select count(*) from app_private.yarnhub_gold_wallets),
  'gc_issued_total',coalesce((select sum(amount) from app_private.yarnhub_wallet_transactions where currency='gold_coins' and amount>0),0),
  'gc_converted_out',coalesce((select -sum(amount) from app_private.yarnhub_wallet_transactions where currency='gold_coins' and amount<0 and transaction_type ilike '%convert%'),0),
  'frozen_wallets',(select count(*) from app_private.yarnhub_bonus_wallets where wallet_frozen),
  'member_count',(select count(*) from public.profiles),
  'updated_at',(select updated_at from app_private.yarnhub_economy_settings where id=1),
  'settings',(select to_jsonb(s)-'id' from app_private.yarnhub_economy_settings s where id=1)
 ) into v_result;
 return v_result;
end;$function$;
create or replace function public.yarnhub_owner_economy_leaderboard()
returns table(rank_number bigint,user_id uuid,username text,display_name text,avatar_url text,yc_balance bigint,wallet_frozen boolean)
language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 return query select row_number() over(order by w.balance desc,p.username asc),p.id,p.username,p.display_name,p.avatar_url,w.balance,w.wallet_frozen
 from app_private.yarnhub_bonus_wallets w join public.profiles p on p.id=w.user_id
 where w.balance>0 order by w.balance desc,p.username asc limit 10;
end;$function$;
commit;