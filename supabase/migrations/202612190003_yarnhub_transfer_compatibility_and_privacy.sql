begin;
create or replace function public.yarnhub_send_member_currency(p_recipient_username text,p_currency text,p_amount bigint)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_currency text:=lower(trim(p_currency));
begin
 if v_currency not in ('credits','yarnhub_coins') then raise exception 'Gold Coins cannot be transferred between members'; end if;
 return public.yarnhub_transfer_yc(p_recipient_username,p_amount);
end;$function$;

drop function public.yarnhub_get_bonus_status(uuid);
create function public.yarnhub_get_bonus_status(p_user_id uuid)
returns table(balance bigint,next_available_at timestamptz)
language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null or auth.uid()<>p_user_id then raise exception 'You may only view your own YarnHub Coins balance'; end if;
 return query select w.balance,w.next_available_at from app_private.yarnhub_bonus_wallets w where w.user_id=p_user_id;
end;$function$;

create or replace function public.yarnhub_transfer_yc(p_recipient_username text,p_amount bigint)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_sender uuid:=auth.uid(); v_recipient uuid; v_sender_wallet app_private.yarnhub_bonus_wallets%rowtype;
 v_recipient_wallet app_private.yarnhub_bonus_wallets%rowtype; v_transfer_id uuid; v_fee bigint; v_total bigint;
 v_min bigint; v_max bigint; v_fee_pct numeric; v_sender_rank smallint;
begin
 if v_sender is null then raise exception 'Sign in required'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Enter a valid transfer amount'; end if;
 select transfer_min_yc,transfer_max_yc,transfer_sender_fee_percent into v_min,v_max,v_fee_pct from app_private.yarnhub_economy_settings where id=1;
 if p_amount<v_min or p_amount>v_max then raise exception 'Transfers must be between % and % YC',v_min,v_max; end if;
 select current_rank into v_sender_rank from public.yarnhub_member_rank_progress where user_id=v_sender;
 if coalesce(v_sender_rank,0)<4 then raise exception 'YC transfers unlock at Rank 4'; end if;
 select id into v_recipient from public.profiles where lower(username)=lower(trim(p_recipient_username)) limit 1;
 if v_recipient is null then raise exception 'Recipient account not found'; end if;
 if v_recipient=v_sender then raise exception 'You cannot transfer YC to yourself'; end if;
 if v_recipient=(select id from public.profiles where username='system_1') then raise exception 'Transfers to the YarnHub System account are not allowed'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at) values(v_sender,0,now()),(v_recipient,0,now()) on conflict(user_id) do nothing;
 perform 1 from app_private.yarnhub_bonus_wallets where user_id=least(v_sender,v_recipient) for update;
 perform 1 from app_private.yarnhub_bonus_wallets where user_id=greatest(v_sender,v_recipient) for update;
 select * into v_sender_wallet from app_private.yarnhub_bonus_wallets where user_id=v_sender;
 select * into v_recipient_wallet from app_private.yarnhub_bonus_wallets where user_id=v_recipient;
 if v_sender_wallet.wallet_frozen then raise exception 'Your YC wallet is frozen: %',v_sender_wallet.freeze_reason; end if;
 if v_recipient_wallet.wallet_frozen then raise exception 'The recipient YC wallet cannot receive transfers right now'; end if;
 v_fee:=ceil(p_amount*v_fee_pct/100.0)::bigint; v_total:=p_amount+v_fee;
 if v_sender_wallet.balance<v_total then raise exception 'Insufficient YC. You need % YC including the % YC transfer fee',v_total,v_fee; end if;
 v_transfer_id:=gen_random_uuid();
 update app_private.yarnhub_bonus_wallets set balance=balance-v_total,updated_at=now() where user_id=v_sender returning * into v_sender_wallet;
 update app_private.yarnhub_bonus_wallets set balance=balance+p_amount,updated_at=now() where user_id=v_recipient returning * into v_recipient_wallet;
 insert into app_private.yarnhub_member_transfers(id,sender_id,recipient_id,currency,amount) values(v_transfer_id,v_sender,v_recipient,'yarnhub_coins',p_amount);
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,balance_after,reference_id,metadata)
 values
 (v_sender,'yarnhub_coins',-p_amount,'transfer_out','member transfer',v_transfer_id::text||'-out',v_sender_wallet.balance+v_fee,v_transfer_id,jsonb_build_object('recipient_id',v_recipient,'fee_yc',v_fee)),
 (v_sender,'yarnhub_coins',-v_fee,'transfer_fee','member transfer fee',v_transfer_id::text||'-fee',v_sender_wallet.balance,v_transfer_id,jsonb_build_object('recipient_id',v_recipient,'fee_percent',v_fee_pct)),
 (v_recipient,'yarnhub_coins',p_amount,'transfer_in','member transfer',v_transfer_id::text||'-in',v_recipient_wallet.balance,v_transfer_id,jsonb_build_object('sender_id',v_sender));
 return jsonb_build_object('success',true,'transfer_id',v_transfer_id,'amount_yc',p_amount,'fee_yc',v_fee,'total_debited_yc',v_total,
 'sender_balance_yc',v_sender_wallet.balance,'recipient_balance_yc',v_recipient_wallet.balance);
end;$function$;

create or replace function public.yarnhub_get_profile_wallet_presence(p_username text)
returns jsonb language plpgsql stable security definer set search_path=''
as $function$
declare v_uid uuid:=auth.uid(); v_member_id uuid; v_yc bigint:=0; v_last_seen timestamptz; v_activity text; v_activity_updated timestamptz;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p where lower(p.username)=lower(trim(p_username)) limit 1;
 if v_member_id is null then return null; end if;
 if v_member_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and not coalesce(app_private.yarnhub_is_platform_owner(),false) then
  return jsonb_build_object('private_account',true,'message','Private Account — This account is reserved for YarnHub Owner use.');
 end if;
 select coalesce(w.balance,0)::bigint into v_yc from (select 1) seed left join app_private.yarnhub_bonus_wallets w on w.user_id=v_member_id;
 select rp.last_heartbeat_at into v_last_seen from public.yarnhub_member_rank_progress rp where rp.user_id=v_member_id;
 select a.activity_label,a.updated_at into v_activity,v_activity_updated from public.yarnhub_member_activity a where a.user_id=v_member_id;
 return jsonb_build_object('yarnhub_coins',v_yc,'credits',v_yc,'last_seen_at',v_last_seen,
 'is_online',coalesce(v_last_seen>=clock_timestamp()-interval '45 seconds',false),
 'activity_label',case when v_last_seen>=clock_timestamp()-interval '45 seconds' and v_activity_updated>=clock_timestamp()-interval '45 seconds' then v_activity else null end);
end;$function$;
revoke all on function public.yarnhub_send_member_currency(text,text,bigint) from public,anon;
grant execute on function public.yarnhub_send_member_currency(text,text,bigint) to authenticated;
revoke all on function public.yarnhub_get_bonus_status(uuid) from public,anon;
grant execute on function public.yarnhub_get_bonus_status(uuid) to authenticated;
commit;