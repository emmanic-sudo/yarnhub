begin;
alter table app_private.yarnhub_football_test_bet_legs
 add column if not exists settlement_result text not null default 'pending',
 add column if not exists settled_at timestamptz,
 add column if not exists settlement_note text;
alter table app_private.yarnhub_football_test_bet_legs
 add constraint yarnhub_football_test_leg_result_check check(settlement_result in ('pending','won','lost','void'));
alter table app_private.yarnhub_football_test_bets
 add column if not exists cashout_offer_yc bigint,
 add column if not exists cashout_offer_expires_at timestamptz,
 add column if not exists cashout_offer_reason text,
 add column if not exists cashout_updated_at timestamptz;
create table if not exists app_private.yarnhub_football_test_cashout_history(
 id bigint generated always as identity primary key,
 bet_id uuid not null references app_private.yarnhub_football_test_bets(id),
 wallet_id uuid not null references app_private.yarnhub_football_test_wallets(id),
 action text not null check(action in ('offer_created','offer_withdrawn','offer_accepted','offer_expired')),
 amount_yc bigint,
 reason text,
 actor_id uuid,
 created_at timestamptz not null default now()
);
alter table app_private.yarnhub_football_test_cashout_history enable row level security;
revoke all on app_private.yarnhub_football_test_cashout_history from public,anon,authenticated;

create or replace function public.yarnhub_owner_football_test_cashout_offer(
 p_bet_id uuid,p_offer_yc bigint,p_expires_in_seconds integer,p_reason text
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare b app_private.yarnhub_football_test_bets%rowtype; v_max bigint;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_offer_yc is null or p_offer_yc<0 or p_expires_in_seconds not between 15 and 900 or length(trim(coalesce(p_reason,'')))<3 then raise exception 'Provide a non-negative offer, 15–900 second expiry and reason'; end if;
 select * into b from app_private.yarnhub_football_test_bets where id=p_bet_id for update;
 if not found or b.status<>'open' then raise exception 'Only open test bets can receive a Cash Out offer'; end if;
 select coalesce(sum(l.settlement_result='lost')::int,0) into v_max from app_private.yarnhub_football_test_bet_legs l where l.bet_id=p_bet_id;
 if v_max>0 then raise exception 'A bet with a losing leg cannot receive Cash Out'; end if;
 if p_offer_yc>b.potential_return_yc then raise exception 'Cash Out cannot exceed the potential return'; end if;
 update app_private.yarnhub_football_test_bets set cashout_offer_yc=p_offer_yc,
  cashout_offer_expires_at=now()+make_interval(secs=>p_expires_in_seconds),
  cashout_offer_reason=trim(p_reason),cashout_updated_at=now() where id=p_bet_id;
 insert into app_private.yarnhub_football_test_cashout_history(bet_id,wallet_id,action,amount_yc,reason,actor_id)
 values(p_bet_id,b.wallet_id,'offer_created',p_offer_yc,trim(p_reason),auth.uid());
 insert into app_private.yarnhub_football_test_bet_audit(bet_id,wallet_id,action,reason,actor_id,before_state,after_state)
 values(p_bet_id,b.wallet_id,'cashout_offer_created',trim(p_reason),auth.uid(),
 jsonb_build_object('offer_yc',b.cashout_offer_yc),jsonb_build_object('offer_yc',p_offer_yc,'expires_at',now()+make_interval(secs=>p_expires_in_seconds)));
 return jsonb_build_object('success',true,'bet_id',p_bet_id,'offer_yc',p_offer_yc,'expires_at',now()+make_interval(secs=>p_expires_in_seconds));
end;$function$;

create or replace function public.yarnhub_owner_football_test_cashout_accept(p_bet_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare b app_private.yarnhub_football_test_bets%rowtype; w app_private.yarnhub_football_test_wallets%rowtype; v_offer bigint;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select * into b from app_private.yarnhub_football_test_bets where id=p_bet_id for update;
 if not found or b.status<>'open' then raise exception 'Bet is not open'; end if;
 if b.cashout_offer_yc is null or b.cashout_offer_expires_at<=now() then raise exception 'Cash Out offer is unavailable or expired'; end if;
 v_offer:=b.cashout_offer_yc;
 select * into w from app_private.yarnhub_football_test_wallets where id=b.wallet_id and is_active for update;
 if not found then raise exception 'Test wallet is inactive'; end if;
 update app_private.yarnhub_football_test_wallets set balance_yc=balance_yc+v_offer,updated_at=now() where id=b.wallet_id returning * into w;
 update app_private.yarnhub_football_test_bets set status='cashed_out',payout_yc=v_offer,settled_at=now(),
 cashout_offer_yc=null,cashout_offer_expires_at=null where id=p_bet_id;
 insert into app_private.yarnhub_football_test_wallet_ledger(wallet_id,amount_yc,balance_after_yc,entry_type,reference_id,idempotency_key,note,created_by)
 values(b.wallet_id,v_offer,w.balance_yc,'cashout_payout',p_bet_id,'cashout:'||p_bet_id::text,'Accepted Cash Out · '||b.bet_reference,auth.uid());
 insert into app_private.yarnhub_football_test_cashout_history(bet_id,wallet_id,action,amount_yc,reason,actor_id)
 values(p_bet_id,b.wallet_id,'offer_accepted',v_offer,'Cash Out accepted in private QA',auth.uid());
 insert into app_private.yarnhub_football_test_bet_audit(bet_id,wallet_id,action,reason,actor_id,before_state,after_state)
 values(p_bet_id,b.wallet_id,'cashout_accepted','Private test Cash Out accepted',auth.uid(),
 jsonb_build_object('status','open','offer_yc',v_offer),jsonb_build_object('status','cashed_out','payout_yc',v_offer,'balance_yc',w.balance_yc));
 return jsonb_build_object('success',true,'status','cashed_out','payout_yc',v_offer,'wallet_balance_yc',w.balance_yc);
end;$function$;

create or replace function public.yarnhub_owner_football_test_settle_bet(
 p_bet_id uuid,p_leg_results jsonb,p_reason text
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare b app_private.yarnhub_football_test_bets%rowtype; w app_private.yarnhub_football_test_wallets%rowtype;
 v_count integer; v_pending integer; v_lost integer; v_void integer; v_won integer; v_odds numeric:=1; v_payout bigint:=0; v_status text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if jsonb_typeof(p_leg_results)<>'array' or length(trim(coalesce(p_reason,'')))<3 then raise exception 'Provide result entries and a settlement reason'; end if;
 select * into b from app_private.yarnhub_football_test_bets where id=p_bet_id for update;
 if not found or b.status<>'open' then raise exception 'Only open test bets can be settled'; end if;
 if (select count(*) from jsonb_array_elements(p_leg_results))<>(select count(*) from app_private.yarnhub_football_test_bet_legs where bet_id=p_bet_id) then raise exception 'Supply exactly one result for every bet selection'; end if;
 update app_private.yarnhub_football_test_bet_legs l set settlement_result=x.result,settled_at=now(),settlement_note=trim(p_reason)
 from (select (value->>'leg_id')::bigint leg_id,value->>'result' result from jsonb_array_elements(p_leg_results)) x
 where l.id=x.leg_id and l.bet_id=p_bet_id and x.result in ('won','lost','void');
 get diagnostics v_count=row_count;
 if v_count<>(select count(*) from app_private.yarnhub_football_test_bet_legs where bet_id=p_bet_id) then raise exception 'Invalid or incomplete selection results'; end if;
 select count(*) filter(where settlement_result='pending'),count(*) filter(where settlement_result='lost'),
 count(*) filter(where settlement_result='void'),count(*) filter(where settlement_result='won'),
 coalesce(exp(sum(ln(case when settlement_result='void' then 1 else odds_snapshot end))) filter(where settlement_result in ('won','void')),1)
 into v_pending,v_lost,v_void,v_won,v_odds from app_private.yarnhub_football_test_bet_legs where bet_id=p_bet_id;
 if v_pending>0 then raise exception 'All selections must have a final result'; end if;
 if v_lost>0 then v_status:='lost';v_payout:=0;
 else v_status:='won';v_payout:=round(b.stake_yc*v_odds,0)::bigint; end if;
 if v_payout>0 then
  select * into w from app_private.yarnhub_football_test_wallets where id=b.wallet_id and is_active for update;
  if not found then raise exception 'Test wallet is inactive'; end if;
  update app_private.yarnhub_football_test_wallets set balance_yc=balance_yc+v_payout,updated_at=now() where id=b.wallet_id returning * into w;
  insert into app_private.yarnhub_football_test_wallet_ledger(wallet_id,amount_yc,balance_after_yc,entry_type,reference_id,idempotency_key,note,created_by)
  values(b.wallet_id,v_payout,w.balance_yc,'bet_settlement_payout',p_bet_id,'settle:'||p_bet_id::text,'Settlement payout · '||b.bet_reference,auth.uid());
 end if;
 update app_private.yarnhub_football_test_bets set status=v_status,payout_yc=v_payout,settled_at=now(),
 cashout_offer_yc=null,cashout_offer_expires_at=null where id=p_bet_id;
 insert into app_private.yarnhub_football_test_bet_audit(bet_id,wallet_id,action,reason,actor_id,before_state,after_state)
 values(p_bet_id,b.wallet_id,'bet_settled',trim(p_reason),auth.uid(),
 jsonb_build_object('status','open','stake_yc',b.stake_yc),
 jsonb_build_object('status',v_status,'payout_yc',v_payout,'void_legs',v_void,'winning_legs',v_won,'losing_legs',v_lost));
 return jsonb_build_object('success',true,'status',v_status,'payout_yc',v_payout,'void_legs',v_void,'wallet_balance_yc',case when v_payout>0 then w.balance_yc else null end);
end;$function$;

revoke all on function public.yarnhub_owner_football_test_cashout_offer(uuid,bigint,integer,text) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_test_cashout_accept(uuid) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_test_settle_bet(uuid,jsonb,text) from public,anon,authenticated;
grant execute on function public.yarnhub_owner_football_test_cashout_offer(uuid,bigint,integer,text) to authenticated;
grant execute on function public.yarnhub_owner_football_test_cashout_accept(uuid) to authenticated;
grant execute on function public.yarnhub_owner_football_test_settle_bet(uuid,jsonb,text) to authenticated;
commit;