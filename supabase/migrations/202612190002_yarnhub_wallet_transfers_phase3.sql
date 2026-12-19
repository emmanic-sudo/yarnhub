begin;

alter table app_private.yarnhub_bonus_wallets
  alter column balance type bigint using balance::bigint;

drop function app_private.yarnhub_claim_bonus(uuid);
drop function app_private.yarnhub_get_bonus_status(uuid);
drop function app_private.yarnhub_start_bonus_wait(uuid,boolean);

create function app_private.yarnhub_claim_bonus(p_user_id uuid)
returns table(ok boolean,balance bigint,next_available_at timestamptz,wait_seconds integer)
language plpgsql security definer set search_path=''
as $function$
declare w app_private.yarnhub_bonus_wallets%rowtype; claim_id bigint; v_amount integer; v_daily_cap integer; v_claims_today bigint;
begin
 if p_user_id is null then raise exception 'A member account is required'; end if;
 if p_user_id=(select id from public.profiles where username='system_1') then raise exception 'YarnHub System is a game bot and cannot claim member bonuses'; end if;
 select yc_claim_amount,yc_daily_claim_cap into v_amount,v_daily_cap from app_private.yarnhub_economy_settings where id=1;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at) values(p_user_id,0,now()) on conflict(user_id) do nothing;
 select * into w from app_private.yarnhub_bonus_wallets where user_id=p_user_id for update;
 if w.wallet_frozen then raise exception 'Your YarnHub Coins wallet is temporarily frozen'; end if;
 if v_daily_cap is not null then
  select count(*) into v_claims_today from app_private.yarnhub_bonus_claims
  where user_id=p_user_id and claimed_at >= (now() at time zone 'Africa/Lagos')::date::timestamp at time zone 'Africa/Lagos';
  if v_claims_today>=v_daily_cap then
   return query select false,w.balance,w.next_available_at,greatest(1,extract(epoch from ((date_trunc('day',now() at time zone 'Africa/Lagos')+interval '1 day') at time zone 'Africa/Lagos'-now()))::integer); return;
  end if;
 end if;
 if w.next_available_at is not null and w.next_available_at>now() then
  return query select false,w.balance,w.next_available_at,greatest(1,ceil(extract(epoch from(w.next_available_at-now())))::integer); return;
 end if;
 update app_private.yarnhub_bonus_wallets set balance=balance+v_amount,
  next_available_at=now()+make_interval(mins=>(select yc_claim_interval_minutes from app_private.yarnhub_economy_settings where id=1)),updated_at=now()
 where user_id=p_user_id returning * into w;
 insert into app_private.yarnhub_bonus_claims(user_id,amount) values(p_user_id,v_amount) returning id into claim_id;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,balance_after,metadata)
 values(p_user_id,'yarnhub_coins',v_amount,'claim','30-minute YC claim','yc-claim-'||claim_id,w.balance,jsonb_build_object('claim_id',claim_id));
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,credit_claim_points) values((now() at time zone 'Africa/Lagos')::date,p_user_id,3)
 on conflict(competition_date,user_id) do update set credit_claim_points=app_private.yarnhub_member_day_points.credit_claim_points+3,updated_at=now();
 return query select true,w.balance,w.next_available_at,0;
end;$function$;

create function app_private.yarnhub_get_bonus_status(p_user_id uuid)
returns table(balance bigint,next_available_at timestamptz)
language sql security definer set search_path=''
as $function$ select w.balance,w.next_available_at from app_private.yarnhub_bonus_wallets w where w.user_id=p_user_id; $function$;

create function app_private.yarnhub_start_bonus_wait(p_user_id uuid,p_is_logout boolean default false)
returns table(balance bigint,next_available_at timestamptz)
language plpgsql security definer set search_path=''
as $function$
begin
 if p_user_id is null then raise exception 'A member account is required'; end if;
 insert into app_private.yarnhub_bonus_wallets as bw(user_id,balance,next_available_at,last_logout_at,updated_at)
 values(p_user_id,0,case when p_is_logout then now() else now()+interval '30 minutes' end,case when p_is_logout then now() else null end,now())
 on conflict(user_id) do update set next_available_at=case when p_is_logout then now() else now()+interval '30 minutes' end,
 last_logout_at=case when p_is_logout then now() else null end,updated_at=now();
 insert into app_private.yarnhub_gold_wallets as gw(user_id,balance,next_available_at,last_logout_at,updated_at)
 values(p_user_id,0,case when p_is_logout then now() else now()+interval '30 minutes' end,case when p_is_logout then now() else null end,now())
 on conflict(user_id) do update set next_available_at=case when p_is_logout then now() else now()+interval '30 minutes' end,
 last_logout_at=case when p_is_logout then now() else null end,updated_at=now();
 return query select bw.balance,bw.next_available_at from app_private.yarnhub_bonus_wallets bw where bw.user_id=p_user_id;
end;$function$;

create or replace function app_private.yarnhub_claim_gold(p_user_id uuid)
returns table(ok boolean,balance bigint,next_available_at timestamptz,wait_seconds integer)
language plpgsql security definer set search_path=''
as $function$
declare w app_private.yarnhub_gold_wallets%rowtype; claim_id bigint; v_amount integer; v_interval integer;
begin
 if p_user_id is null then raise exception 'A member account is required'; end if;
 if p_user_id=(select id from public.profiles where username='system_1') then raise exception 'YarnHub System is a game bot and cannot claim member bonuses'; end if;
 select gc_claim_amount,gc_claim_interval_minutes into v_amount,v_interval from app_private.yarnhub_economy_settings where id=1;
 insert into app_private.yarnhub_gold_wallets(user_id,balance,next_available_at) values(p_user_id,0,now()+make_interval(mins=>v_interval)) on conflict(user_id) do nothing;
 select * into w from app_private.yarnhub_gold_wallets where user_id=p_user_id for update;
 if w.next_available_at is not null and w.next_available_at>now() then
  return query select false,w.balance,w.next_available_at,greatest(1,ceil(extract(epoch from(w.next_available_at-now())))::integer); return;
 end if;
 update app_private.yarnhub_gold_wallets set balance=balance+v_amount,next_available_at=now()+make_interval(mins=>v_interval),updated_at=now()
 where user_id=p_user_id returning * into w;
 insert into app_private.yarnhub_gold_claims(user_id,amount) values(p_user_id,v_amount) returning id into claim_id;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,balance_after,metadata)
 values(p_user_id,'gold_coins',v_amount,'claim','30-minute Gold Coin claim','gold-claim-'||claim_id,w.balance,jsonb_build_object('claim_id',claim_id));
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,gold_claim_points) values((now() at time zone 'Africa/Lagos')::date,p_user_id,2)
 on conflict(competition_date,user_id) do update set gold_claim_points=app_private.yarnhub_member_day_points.gold_claim_points+2,updated_at=now();
 return query select true,w.balance,w.next_available_at,0;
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
 (v_sender,'yarnhub_coins',-p_amount,'transfer_out','member transfer',v_transfer_id::text||'-out',v_sender_wallet.balance,v_transfer_id,jsonb_build_object('recipient_id',v_recipient,'fee_yc',v_fee)),
 (v_sender,'yarnhub_coins',-v_fee,'transfer_fee','member transfer fee',v_transfer_id::text||'-fee',v_sender_wallet.balance,v_transfer_id,jsonb_build_object('recipient_id',v_recipient,'fee_percent',v_fee_pct)),
 (v_recipient,'yarnhub_coins',p_amount,'transfer_in','member transfer',v_transfer_id::text||'-in',v_recipient_wallet.balance,v_transfer_id,jsonb_build_object('sender_id',v_sender));
 return jsonb_build_object('success',true,'transfer_id',v_transfer_id,'amount_yc',p_amount,'fee_yc',v_fee,'total_debited_yc',v_total,'sender_balance_yc',v_sender_wallet.balance,'recipient_balance_yc',v_recipient_wallet.balance);
end;$function$;

create or replace function public.yarnhub_convert_gc_to_yc(p_gc_amount bigint)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid(); v_gc app_private.yarnhub_gold_wallets%rowtype; v_yc app_private.yarnhub_bonus_wallets%rowtype;
 v_rate numeric; v_yc_amount bigint; v_ref uuid:=gen_random_uuid();
begin
 if v_user is null then raise exception 'Sign in required'; end if;
 if p_gc_amount is null or p_gc_amount<1 then raise exception 'Enter at least 1 GC'; end if;
 select gc_to_yc_rate into v_rate from app_private.yarnhub_economy_settings where id=1;
 if v_rate<>trunc(v_rate) then raise exception 'The configured conversion rate is invalid'; end if;
 v_yc_amount:=p_gc_amount*v_rate::bigint;
 insert into app_private.yarnhub_gold_wallets(user_id,balance,next_available_at) values(v_user,0,now()) on conflict(user_id) do nothing;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at) values(v_user,0,now()) on conflict(user_id) do nothing;
 perform 1 from app_private.yarnhub_gold_wallets where user_id=v_user for update;
 perform 1 from app_private.yarnhub_bonus_wallets where user_id=v_user for update;
 select * into v_gc from app_private.yarnhub_gold_wallets where user_id=v_user;
 select * into v_yc from app_private.yarnhub_bonus_wallets where user_id=v_user;
 if v_yc.wallet_frozen then raise exception 'Your YC wallet is temporarily frozen'; end if;
 if v_gc.balance<p_gc_amount then raise exception 'Insufficient Gold Coins'; end if;
 update app_private.yarnhub_gold_wallets set balance=balance-p_gc_amount,updated_at=now() where user_id=v_user returning * into v_gc;
 update app_private.yarnhub_bonus_wallets set balance=balance+v_yc_amount,updated_at=now() where user_id=v_user returning * into v_yc;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,balance_after,reference_id,metadata)
 values
 (v_user,'gold_coins',-p_gc_amount,'conversion_out','GC to YC conversion',v_ref::text||'-gc',v_gc.balance,v_ref,jsonb_build_object('converted_to_yc',v_yc_amount,'rate',v_rate)),
 (v_user,'yarnhub_coins',v_yc_amount,'conversion_in','GC to YC conversion',v_ref::text||'-yc',v_yc.balance,v_ref,jsonb_build_object('converted_from_gc',p_gc_amount,'rate',v_rate));
 return jsonb_build_object('success',true,'gc_spent',p_gc_amount,'yc_received',v_yc_amount,'gc_balance',v_gc.balance,'yc_balance',v_yc.balance,'rate',v_rate);
end;$function$;

create or replace function public.yarnhub_my_wallet()
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid(); v_yc app_private.yarnhub_bonus_wallets%rowtype; v_gc app_private.yarnhub_gold_wallets%rowtype;
begin
 if v_user is null then raise exception 'Sign in required'; end if;
 select * into v_yc from app_private.yarnhub_bonus_wallets where user_id=v_user;
 select * into v_gc from app_private.yarnhub_gold_wallets where user_id=v_user;
 return jsonb_build_object('yarnhub_coins',coalesce(v_yc.balance,0),'gold_coins',coalesce(v_gc.balance,0),
 'yc_wallet_frozen',coalesce(v_yc.wallet_frozen,false),
 'yc_freeze_reason',case when coalesce(v_yc.wallet_frozen,false) then v_yc.freeze_reason else null end,
 'yc_next_claim_at',v_yc.next_available_at,'gc_next_claim_at',v_gc.next_available_at,
 'conversion_rate_gc_to_yc',(select gc_to_yc_rate from app_private.yarnhub_economy_settings where id=1),
 'yc_transfer_min',(select transfer_min_yc from app_private.yarnhub_economy_settings where id=1),
 'yc_transfer_max',(select transfer_max_yc from app_private.yarnhub_economy_settings where id=1),
 'yc_transfer_fee_percent',(select transfer_sender_fee_percent from app_private.yarnhub_economy_settings where id=1));
end;$function$;

create or replace function public.yarnhub_my_wallet_history(p_limit integer default 50,p_offset integer default 0,p_currency text default null)
returns table(transaction_id bigint,currency text,amount bigint,transaction_type text,source text,created_at timestamptz,balance_after bigint,reference_id uuid,metadata jsonb)
language plpgsql security definer set search_path=''
as $function$
declare v_user uuid:=auth.uid();
begin
 if v_user is null then raise exception 'Sign in required'; end if;
 if p_limit is null or p_limit<1 or p_limit>100 then raise exception 'Limit must be between 1 and 100'; end if;
 if p_offset is null or p_offset<0 then raise exception 'Offset cannot be negative'; end if;
 if p_currency is not null and p_currency not in ('yarnhub_coins','credits','gold_coins') then raise exception 'Unsupported currency filter'; end if;
 return query select t.id,case when t.currency='credits' then 'yarnhub_coins' else t.currency end,
 t.amount,t.transaction_type,t.source,t.created_at,t.balance_after,t.reference_id,t.metadata
 from app_private.yarnhub_wallet_transactions t where t.user_id=v_user
 and (p_currency is null or t.currency=p_currency or (p_currency='yarnhub_coins' and t.currency='credits'))
 order by t.created_at desc,t.id desc limit p_limit offset p_offset;
end;$function$;

create or replace function public.yarnhub_get_profile_wallet_presence(p_username text)
returns jsonb language plpgsql stable security definer set search_path=''
as $function$
declare v_uid uuid:=auth.uid(); v_member_id uuid; v_yc bigint:=0; v_gold bigint:=0; v_last_seen timestamptz; v_activity text; v_activity_updated timestamptz;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p where lower(p.username)=lower(trim(p_username)) limit 1;
 if v_member_id is null then return null; end if;
 if v_member_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and not coalesce(app_private.yarnhub_is_platform_owner(),false) then
  return jsonb_build_object('private_account',true,'message','Private Account — This account is reserved for YarnHub Owner use.');
 end if;
 select coalesce(w.balance,0)::bigint into v_yc from (select 1) seed left join app_private.yarnhub_bonus_wallets w on w.user_id=v_member_id;
 select coalesce(w.balance,0)::bigint into v_gold from (select 1) seed left join app_private.yarnhub_gold_wallets w on w.user_id=v_member_id;
 select rp.last_heartbeat_at into v_last_seen from public.yarnhub_member_rank_progress rp where rp.user_id=v_member_id;
 select a.activity_label,a.updated_at into v_activity,v_activity_updated from public.yarnhub_member_activity a where a.user_id=v_member_id;
 return jsonb_build_object('yarnhub_coins',v_yc,'credits',v_yc,'gold_coins',v_gold,'last_seen_at',v_last_seen,
 'is_online',coalesce(v_last_seen>=clock_timestamp()-interval '45 seconds',false),
 'activity_label',case when v_last_seen>=clock_timestamp()-interval '45 seconds' and v_activity_updated>=clock_timestamp()-interval '45 seconds' then v_activity else null end);
end;$function$;

revoke all on function app_private.yarnhub_claim_bonus(uuid) from public,anon,authenticated;
revoke all on function app_private.yarnhub_claim_gold(uuid) from public,anon,authenticated;
revoke all on function app_private.yarnhub_get_bonus_status(uuid) from public,anon,authenticated;
revoke all on function app_private.yarnhub_start_bonus_wait(uuid,boolean) from public,anon,authenticated;
grant execute on function app_private.yarnhub_claim_bonus(uuid) to service_role;
grant execute on function app_private.yarnhub_claim_gold(uuid) to service_role;
grant execute on function app_private.yarnhub_get_bonus_status(uuid) to service_role;
grant execute on function app_private.yarnhub_start_bonus_wait(uuid,boolean) to service_role;

revoke all on function public.yarnhub_transfer_yc(text,bigint) from public,anon;
revoke all on function public.yarnhub_convert_gc_to_yc(bigint) from public,anon;
revoke all on function public.yarnhub_my_wallet() from public,anon;
revoke all on function public.yarnhub_my_wallet_history(integer,integer,text) from public,anon;
grant execute on function public.yarnhub_transfer_yc(text,bigint) to authenticated;
grant execute on function public.yarnhub_convert_gc_to_yc(bigint) to authenticated;
grant execute on function public.yarnhub_my_wallet() to authenticated;
grant execute on function public.yarnhub_my_wallet_history(integer,integer,text) to authenticated;

commit;