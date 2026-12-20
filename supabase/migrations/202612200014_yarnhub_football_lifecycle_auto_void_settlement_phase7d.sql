create or replace function public.yarnhub_owner_football_apply_lifecycle(
 p_fixture_id uuid,p_action text,p_reason text,p_new_kickoff timestamptz default null
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare f app_private.yarnhub_football_fixtures%rowtype; v_bets integer:=0; v_legs integer:=0; v_settled integer:=0; v_bet record; v_results jsonb; v_result jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_action not in ('postponed','rescheduled','cancelled','abandoned') or length(trim(coalesce(p_reason,'')))<3 then raise exception 'A supported lifecycle action and reason are required'; end if;
 select * into f from app_private.yarnhub_football_fixtures where id=p_fixture_id for update;
 if not found then raise exception 'Fixture not found'; end if;
 if f.result_status='confirmed' and p_action<>'rescheduled' then raise exception 'Confirmed fixture cannot be changed without a separate correction review'; end if;
 if p_action='rescheduled' and (p_new_kickoff is null or p_new_kickoff<=now()) then raise exception 'Rescheduled fixture requires a future kickoff'; end if;
 if p_action='postponed' then
  update app_private.yarnhub_football_fixtures set match_status='postponed',is_live=false,is_suspended=true,
   result_status='awaiting',result_source='owner_lifecycle',result_reason=trim(p_reason),result_submitted_at=now(),
   result_confirmed_at=null,result_confirmed_by=null,updated_by=auth.uid(),updated_at=now() where id=p_fixture_id;
 elsif p_action='rescheduled' then
  update app_private.yarnhub_football_fixtures set starts_at=p_new_kickoff,match_status='scheduled',is_live=false,
   is_suspended=false,result_status='awaiting',result_source='owner_lifecycle',result_reason=trim(p_reason),
   result_submitted_at=now(),result_confirmed_at=null,result_confirmed_by=null,updated_by=auth.uid(),updated_at=now()
   where id=p_fixture_id;
 else
  update app_private.yarnhub_football_fixtures set match_status=p_action,is_live=false,is_suspended=true,
   result_status='confirmed',result_source='owner_lifecycle',result_reason=trim(p_reason),result_submitted_at=now(),
   result_confirmed_at=now(),result_confirmed_by=auth.uid(),updated_by=auth.uid(),updated_at=now() where id=p_fixture_id;
  update app_private.yarnhub_football_test_bet_legs set settlement_result='void',settled_at=now(),
   settlement_note=trim(p_reason)
  where fixture_id=p_fixture_id and settlement_result='pending';
  get diagnostics v_legs=row_count;
  for v_bet in
   select distinct b.id from app_private.yarnhub_football_test_bets b
   join app_private.yarnhub_football_test_bet_legs l on l.bet_id=b.id
   where l.fixture_id=p_fixture_id and b.status='open'
  loop
   if not exists(select 1 from app_private.yarnhub_football_test_bet_legs l where l.bet_id=v_bet.id and l.settlement_result='pending') then
    select jsonb_agg(jsonb_build_object('leg_id',l.id,'result',l.settlement_result) order by l.id)
     into v_results from app_private.yarnhub_football_test_bet_legs l where l.bet_id=v_bet.id;
    v_result:=public.yarnhub_owner_football_test_settle_bet(v_bet.id,v_results,'Lifecycle auto-void: '||trim(p_reason));
    v_settled:=v_settled+1;
   end if;
   v_bets:=v_bets+1;
  end loop;
 end if;
 update app_private.yarnhub_football_test_bets b set cashout_offer_yc=null,cashout_offer_expires_at=null,
  cashout_offer_reason=null,cashout_updated_at=now()
 where b.status='open' and exists(select 1 from app_private.yarnhub_football_test_bet_legs l where l.bet_id=b.id and l.fixture_id=p_fixture_id);
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,before_state,after_state)
 values(auth.uid(),'football_fixture_lifecycle',trim(p_reason),
 jsonb_build_object('fixture_id',p_fixture_id,'match_status',f.match_status,'is_suspended',f.is_suspended),
 jsonb_build_object('fixture_id',p_fixture_id,'match_status',p_action,'new_kickoff',p_new_kickoff,'void_legs',v_legs,'affected_bets',v_bets,'settled_bets',v_settled));
 return jsonb_build_object('success',true,'action',p_action,'void_legs',v_legs,'affected_bets',v_bets,'settled_bets',v_settled,
  'remaining_open_bets',(select count(distinct b.id) from app_private.yarnhub_football_test_bets b join app_private.yarnhub_football_test_bet_legs l on l.bet_id=b.id where l.fixture_id=p_fixture_id and b.status='open'));
end;$function$;

create or replace function public.yarnhub_owner_football_test_settle_bet(p_bet_id uuid,p_leg_results jsonb,p_reason text)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare b app_private.yarnhub_football_test_bets%rowtype; w app_private.yarnhub_football_test_wallets%rowtype;
 v_count integer; v_pending integer; v_lost integer; v_void integer; v_won integer; v_odds numeric:=1; v_payout bigint:=0; v_status text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if jsonb_typeof(p_leg_results)<>'array' or length(trim(coalesce(p_reason,'')))<3 then raise exception 'Provide result entries and a settlement reason'; end if;
 select * into b from app_private.yarnhub_football_test_bets where id=p_bet_id for update;
 if not found or b.status<>'open' then raise exception 'Only open test bets can be settled'; end if;
 if (select count(*) from jsonb_array_elements(p_leg_results))<>(select count(*) from app_private.yarnhub_football_test_bet_legs where bet_id=p_bet_id) then raise exception 'Supply exactly one result for every bet selection'; end if;
 if exists(select 1 from jsonb_array_elements(p_leg_results) x where (x->>'result') not in ('won','lost','void')) then raise exception 'Every selection must have a valid final result'; end if;
 update app_private.yarnhub_football_test_bet_legs l set settlement_result=x.result,settled_at=coalesce(l.settled_at,now()),
 settlement_note=case when l.settlement_result='void' and x.result='void' then coalesce(l.settlement_note,trim(p_reason)) else trim(p_reason) end
 from (select (value->>'leg_id')::bigint leg_id,value->>'result' result from jsonb_array_elements(p_leg_results)) x
 where l.id=x.leg_id and l.bet_id=p_bet_id and x.result in ('won','lost','void');
 get diagnostics v_count=row_count;
 if v_count<>(select count(*) from app_private.yarnhub_football_test_bet_legs where bet_id=p_bet_id) then raise exception 'Invalid or incomplete selection results'; end if;
 select count(*) filter(where settlement_result='pending'),count(*) filter(where settlement_result='lost'),
 count(*) filter(where settlement_result='void'),count(*) filter(where settlement_result='won'),
 coalesce(exp(sum(ln(case when settlement_result='void' then 1 else odds_snapshot end)) filter(where settlement_result in ('won','void'))),1)
 into v_pending,v_lost,v_void,v_won,v_odds from app_private.yarnhub_football_test_bet_legs where bet_id=p_bet_id;
 if v_pending>0 then raise exception 'All selections must have a final result'; end if;
 if v_lost>0 then v_status:='lost';v_payout:=0;
 elsif v_won=0 and v_void>0 then v_status:='void';v_payout:=b.stake_yc;
 else v_status:='won';v_payout:=round(b.stake_yc*v_odds,0)::bigint; end if;
 if v_payout>0 then
  select * into w from app_private.yarnhub_football_test_wallets where id=b.wallet_id and is_active for update;
  if not found then raise exception 'Test wallet is inactive'; end if;
  update app_private.yarnhub_football_test_wallets set balance_yc=balance_yc+v_payout,updated_at=now() where id=b.wallet_id returning * into w;
  insert into app_private.yarnhub_football_test_wallet_ledger(wallet_id,amount_yc,balance_after_yc,entry_type,reference_id,idempotency_key,note,created_by)
  values(b.wallet_id,v_payout,w.balance_yc,case when v_status='void' then 'bet_void_refund' else 'bet_return' end,p_bet_id,
  case when v_status='void' then 'void:' else 'settle:' end||p_bet_id::text,
  case when v_status='void' then 'Void refund · ' else 'Settlement payout · ' end||b.bet_reference,auth.uid());
 end if;
 update app_private.yarnhub_football_test_bets set status=v_status,payout_yc=v_payout,settled_at=now(),cashout_offer_yc=null,cashout_offer_expires_at=null,cashout_offer_reason=null where id=p_bet_id;
 insert into app_private.yarnhub_football_test_bet_audit(bet_id,wallet_id,action,reason,actor_id,before_state,after_state)
 values(p_bet_id,b.wallet_id,'bet_settled',trim(p_reason),auth.uid(),jsonb_build_object('status','open','stake_yc',b.stake_yc),
 jsonb_build_object('status',v_status,'payout_yc',v_payout,'void_legs',v_void,'winning_legs',v_won,'losing_legs',v_lost));
 return jsonb_build_object('success',true,'status',v_status,'payout_yc',v_payout,'void_legs',v_void,'wallet_balance_yc',case when v_payout>0 then w.balance_yc else null end);
end;$function$;
revoke all on function public.yarnhub_owner_football_apply_lifecycle(uuid,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.yarnhub_owner_football_apply_lifecycle(uuid,text,text,timestamptz) to authenticated;
revoke all on function public.yarnhub_owner_football_test_settle_bet(uuid,jsonb,text) from public,anon,authenticated;
grant execute on function public.yarnhub_owner_football_test_settle_bet(uuid,jsonb,text) to authenticated;