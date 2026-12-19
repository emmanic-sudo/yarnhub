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
 order by w.balance desc,p.username asc limit 10;
end;$function$;

create or replace function public.yarnhub_owner_economy_find_members(p_query text default '',p_limit integer default 20,p_offset integer default 0)
returns table(user_id uuid,username text,display_name text,member_number bigint,yc_balance bigint,gc_balance bigint,wallet_frozen boolean,freeze_reason text)
language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_limit<1 or p_limit>50 or p_offset<0 then raise exception 'Invalid member list range'; end if;
 return query select p.id,p.username,p.display_name,p.member_number,coalesce(y.balance,0),coalesce(g.balance,0),coalesce(y.wallet_frozen,false),y.freeze_reason
 from public.profiles p left join app_private.yarnhub_bonus_wallets y on y.user_id=p.id left join app_private.yarnhub_gold_wallets g on g.user_id=p.id
 where coalesce(trim(p_query),'')='' or p.username ilike '%'||trim(p_query)||'%' or coalesce(p.display_name,'') ilike '%'||trim(p_query)||'%'
 order by p.username limit p_limit offset p_offset;
end;$function$;

create or replace function public.yarnhub_owner_set_wallet_freeze(p_user_id uuid,p_freeze boolean,p_reason text)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_actor uuid:=auth.uid(); v_before jsonb; v_after jsonb; v_username text;
begin
 if v_actor is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_user_id is null or p_freeze is null or char_length(trim(coalesce(p_reason,''))) not between 3 and 1000 then raise exception 'Member, action and a reason of at least 3 characters are required'; end if;
 if p_user_id=v_actor then raise exception 'The Owner wallet cannot be frozen through member wallet controls'; end if;
 select username into v_username from public.profiles where id=p_user_id;
 if v_username is null then raise exception 'Member account not found'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance) values(p_user_id,0) on conflict(user_id) do nothing;
 select jsonb_build_object('wallet_frozen',wallet_frozen,'freeze_reason',freeze_reason,'balance',balance) into v_before from app_private.yarnhub_bonus_wallets where user_id=p_user_id for update;
 update app_private.yarnhub_bonus_wallets set wallet_frozen=p_freeze,freeze_reason=case when p_freeze then trim(p_reason) else null end,frozen_at=case when p_freeze then now() else null end,frozen_by=case when p_freeze then v_actor else null end,updated_at=now() where user_id=p_user_id;
 select jsonb_build_object('wallet_frozen',wallet_frozen,'freeze_reason',freeze_reason,'balance',balance) into v_after from app_private.yarnhub_bonus_wallets where user_id=p_user_id;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,target_user_id,reason,before_state,after_state) values(v_actor,case when p_freeze then 'wallet_freeze' else 'wallet_unfreeze' end,p_user_id,trim(p_reason),v_before,v_after);
 return jsonb_build_object('success',true,'username',v_username,'wallet_frozen',p_freeze,'balance',v_after->'balance');
end;$function$;

create or replace function public.yarnhub_owner_economy_update_settings(
 p_yc_claim_amount integer,p_yc_claim_interval_minutes integer,p_gc_claim_amount integer,p_gc_claim_interval_minutes integer,
 p_transfer_min_yc bigint,p_transfer_max_yc bigint,p_transfer_sender_fee_percent numeric,
 p_football_min_stake_yc bigint,p_football_max_stake_yc bigint,p_football_bookmaker_margin_percent numeric,p_football_max_accumulator_selections smallint)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_actor uuid:=auth.uid(); v_before jsonb; v_after jsonb;
begin
 if v_actor is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_yc_claim_amount not between 1 and 1000000 or p_yc_claim_interval_minutes not between 5 and 1440 or p_gc_claim_amount not between 1 and 10000 or p_gc_claim_interval_minutes not between 5 and 1440
  or p_transfer_min_yc<1 or p_transfer_max_yc<p_transfer_min_yc or p_transfer_max_yc>1000000000 or p_transfer_sender_fee_percent not between 0 and 10
  or p_football_min_stake_yc<1 or p_football_max_stake_yc<p_football_min_stake_yc or p_football_max_stake_yc>1000000000
  or p_football_bookmaker_margin_percent not between 0 and 20 or p_football_max_accumulator_selections not between 1 and 30 then raise exception 'One or more economy settings are outside the allowed range'; end if;
 select to_jsonb(s)-'id' into v_before from app_private.yarnhub_economy_settings s where id=1 for update;
 update app_private.yarnhub_economy_settings set yc_claim_amount=p_yc_claim_amount,yc_claim_interval_minutes=p_yc_claim_interval_minutes,gc_claim_amount=p_gc_claim_amount,gc_claim_interval_minutes=p_gc_claim_interval_minutes,
 transfer_min_yc=p_transfer_min_yc,transfer_max_yc=p_transfer_max_yc,transfer_sender_fee_percent=p_transfer_sender_fee_percent,
 football_min_stake_yc=p_football_min_stake_yc,football_max_stake_yc=p_football_max_stake_yc,football_bookmaker_margin_percent=p_football_bookmaker_margin_percent,
 football_max_accumulator_selections=p_football_max_accumulator_selections,updated_at=now(),updated_by=v_actor where id=1;
 select to_jsonb(s)-'id' into v_after from app_private.yarnhub_economy_settings s where id=1;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,before_state,after_state) values(v_actor,'economy_settings_updated','Owner updated future economy reward, transfer and Football Arena limits.',v_before,v_after);
 return jsonb_build_object('success',true,'settings',v_after);
end;$function$;

create or replace function public.yarnhub_owner_economy_audit(p_limit integer default 30)
returns table(audit_id bigint,action text,username text,reason text,before_state jsonb,after_state jsonb,created_at timestamptz)
language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_limit<1 or p_limit>100 then raise exception 'Invalid audit limit'; end if;
 return query select a.id,a.action,p.username,a.reason,a.before_state,a.after_state,a.created_at from app_private.yarnhub_economy_admin_audit a left join public.profiles p on p.id=a.target_user_id order by a.created_at desc limit p_limit;
end;$function$;

revoke all on function public.yarnhub_owner_economy_overview() from public,anon,authenticated;
revoke all on function public.yarnhub_owner_economy_leaderboard() from public,anon,authenticated;
revoke all on function public.yarnhub_owner_economy_find_members(text,integer,integer) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_set_wallet_freeze(uuid,boolean,text) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_economy_update_settings(integer,integer,integer,integer,bigint,bigint,numeric,bigint,bigint,numeric,smallint) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_economy_audit(integer) from public,anon,authenticated;
grant execute on function public.yarnhub_owner_economy_overview() to authenticated;
grant execute on function public.yarnhub_owner_economy_leaderboard() to authenticated;
grant execute on function public.yarnhub_owner_economy_find_members(text,integer,integer) to authenticated;
grant execute on function public.yarnhub_owner_set_wallet_freeze(uuid,boolean,text) to authenticated;
grant execute on function public.yarnhub_owner_economy_update_settings(integer,integer,integer,integer,bigint,bigint,numeric,bigint,bigint,numeric,smallint) to authenticated;
grant execute on function public.yarnhub_owner_economy_audit(integer) to authenticated;
commit;