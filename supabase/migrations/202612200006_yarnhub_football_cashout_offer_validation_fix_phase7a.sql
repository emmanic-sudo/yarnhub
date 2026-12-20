create or replace function public.yarnhub_owner_football_test_cashout_offer(
 p_bet_id uuid,p_offer_yc bigint,p_expires_in_seconds integer,p_reason text
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare b app_private.yarnhub_football_test_bets%rowtype; v_lost integer;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_offer_yc is null or p_offer_yc<0 or p_expires_in_seconds not between 15 and 900 or length(trim(coalesce(p_reason,'')))<3 then raise exception 'Provide a non-negative offer, 15–900 second expiry and reason'; end if;
 select * into b from app_private.yarnhub_football_test_bets where id=p_bet_id for update;
 if not found or b.status<>'open' then raise exception 'Only open test bets can receive a Cash Out offer'; end if;
 select count(*) filter(where settlement_result='lost') into v_lost from app_private.yarnhub_football_test_bet_legs where bet_id=p_bet_id;
 if v_lost>0 then raise exception 'A bet with a losing leg cannot receive Cash Out'; end if;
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