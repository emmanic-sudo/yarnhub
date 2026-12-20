-- YarnHub YHbet Phase 14E: provider-backed member settlement and Cash Out.
alter table app_private.yarnhub_football_market_catalog add column if not exists settlement_supported boolean not null default false;
update app_private.yarnhub_football_market_catalog set settlement_supported=true where market_code in ('match_winner','double_chance','over_under_goals','both_teams_score','correct_score');
CREATE OR REPLACE FUNCTION public.yarnhub_owner_football_auto_publish_provider_markets(p_limit integer DEFAULT 500)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_group record;v_market_id uuid;v_market_status text;v_auto_suspended boolean;
 v_selection record;v_margin numeric;v_enabled boolean;v_created integer:=0;v_opened integer:=0;
 v_refreshed integer:=0;v_suspended integer:=0;v_skipped integer:=0;v_provider_market_id text;v_reason text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select football_arena_enabled,football_bookmaker_margin_percent into v_enabled,v_margin from app_private.yarnhub_economy_settings where id=1;
 if v_margin is null or v_margin<0 or v_margin>=50 then raise exception 'Invalid bookmaker margin setting'; end if;
 for v_group in
  select f.id fixture_id,f.is_live,q.provider_key,q.external_market_id,q.bookmaker_id,
   coalesce(q.total,q.handicap,'') market_line,q.feed_type,mp.yarnhub_market_code,mp.selection_aliases,pc.market_name,
   count(distinct regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g')) selection_count
  from app_private.yarnhub_football_provider_odds_feed q
  join app_private.yarnhub_football_fixtures f on f.id=q.fixture_id
  join app_private.yarnhub_football_provider_market_mappings mp on mp.provider_key=q.provider_key and mp.external_market_id=q.external_market_id and mp.mapping_status='approved'
  join app_private.yarnhub_football_provider_market_catalog pc on pc.provider_key=mp.provider_key and pc.external_market_id=mp.external_market_id
  join app_private.yarnhub_football_market_catalog yc on yc.market_code=mp.yarnhub_market_code and yc.enabled=true and yc.settlement_supported=true
  where q.provider_key='sportmonks' and pc.has_winning_calculations is true and f.is_approved and not f.is_suspended and f.result_status='awaiting'
   and ((f.is_live and q.feed_type='inplay' and f.match_status in ('live','half_time','extra_time','penalties'))
     or (not f.is_live and q.feed_type='pre_match' and f.match_status in ('scheduled','not_started') and f.starts_at>now()))
   and not q.is_suspended and not q.is_stopped and q.decimal_odds>1
   and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
   and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds'))
  group by f.id,f.is_live,q.provider_key,q.external_market_id,q.bookmaker_id,coalesce(q.total,q.handicap,''),q.feed_type,
   mp.yarnhub_market_code,mp.selection_aliases,pc.market_name
  having count(distinct regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'))=(select count(*) from jsonb_object_keys(mp.selection_aliases))
   and count(distinct mp.selection_aliases->>regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'))=(select count(*) from jsonb_object_keys(mp.selection_aliases))
  order by f.id,q.external_market_id limit greatest(1,least(coalesce(p_limit,500),2000))
 loop
  if not coalesce(v_enabled,false) then v_skipped:=v_skipped+1;continue;end if;
  v_provider_market_id:=v_group.external_market_id::text||':'||coalesce(v_group.bookmaker_id::text,'unknown')||':'||v_group.market_line;
  v_reason:='Automatically published from an approved provider mapping and a complete, fresh provider quote set.';
  select id,status,auto_suspended into v_market_id,v_market_status,v_auto_suspended from app_private.yarnhub_football_markets
   where fixture_id=v_group.fixture_id and provider_market_id=v_provider_market_id and odds_source='provider' for update;
  if not found then
   insert into app_private.yarnhub_football_markets(fixture_id,market_code,market_label,market_line,provider_market_id,status,
    provider_verified,odds_source,created_by,updated_by,admin_reason,auto_suspended,last_auto_publish_at)
   values(v_group.fixture_id,v_group.yarnhub_market_code,v_group.market_name,v_group.market_line,v_provider_market_id,
    'open',true,'provider',auth.uid(),auth.uid(),v_reason,false,now()) returning id into v_market_id;
   v_created:=v_created+1;
   insert into app_private.yarnhub_football_auto_market_audit(fixture_id,market_id,action,external_market_id,bookmaker_id,provider_market_id,selection_count,reason)
   values(v_group.fixture_id,v_market_id,'created_and_opened',v_group.external_market_id,v_group.bookmaker_id,v_provider_market_id,v_group.selection_count,v_reason);
  else
   if v_market_status='closed' or (v_market_status='suspended' and not coalesce(v_auto_suspended,false)) then v_skipped:=v_skipped+1;continue;end if;
   if v_market_status='draft' or (v_market_status='suspended' and coalesce(v_auto_suspended,false)) then
    update app_private.yarnhub_football_markets set status='open',provider_verified=true,auto_suspended=false,
     auto_suspend_reason=null,last_auto_publish_at=now(),updated_at=now(),updated_by=auth.uid(),admin_reason=v_reason where id=v_market_id;
    v_opened:=v_opened+1;
    insert into app_private.yarnhub_football_auto_market_audit(fixture_id,market_id,action,external_market_id,bookmaker_id,provider_market_id,selection_count,reason)
    values(v_group.fixture_id,v_market_id,'reopened_with_fresh_odds',v_group.external_market_id,v_group.bookmaker_id,v_provider_market_id,v_group.selection_count,v_reason);
   else update app_private.yarnhub_football_markets set provider_verified=true,last_auto_publish_at=now(),updated_at=now() where id=v_market_id;v_refreshed:=v_refreshed+1;end if;
  end if;
  for v_selection in
   select distinct on (regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'))
    q.id,q.external_odds_id,q.selection_label,q.decimal_odds,
    mp.selection_aliases->>regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g') selection_key
   from app_private.yarnhub_football_provider_odds_feed q
   join app_private.yarnhub_football_provider_market_mappings mp on mp.provider_key=q.provider_key and mp.external_market_id=q.external_market_id and mp.mapping_status='approved'
   where q.fixture_id=v_group.fixture_id and q.provider_key=v_group.provider_key and q.external_market_id=v_group.external_market_id
    and q.bookmaker_id is not distinct from v_group.bookmaker_id and coalesce(q.total,q.handicap,'')=v_group.market_line and q.feed_type=v_group.feed_type
    and not q.is_suspended and not q.is_stopped and q.decimal_odds>1
    and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
    and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds'))
   order by regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'),q.received_at desc,q.id desc
  loop
   insert into app_private.yarnhub_football_market_selections(market_id,selection_key,selection_label,provider_selection_id,
    provider_decimal_odds,offered_decimal_odds,is_active,updated_at)
   values(v_market_id,v_selection.selection_key,v_selection.selection_label,coalesce(v_selection.external_odds_id::text,v_selection.id::text),
    v_selection.decimal_odds,round(1+(v_selection.decimal_odds-1)*(1-v_margin/100),4),true,now())
   on conflict(market_id,selection_key) do update set selection_label=excluded.selection_label,provider_selection_id=excluded.provider_selection_id,
    provider_decimal_odds=excluded.provider_decimal_odds,offered_decimal_odds=excluded.offered_decimal_odds,is_active=true,updated_at=now();
  end loop;
  update app_private.yarnhub_football_market_selections s set is_active=false,updated_at=now()
   where s.market_id=v_market_id and not exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
    where q.fixture_id=v_group.fixture_id and q.provider_key=v_group.provider_key and q.external_market_id=v_group.external_market_id
     and q.bookmaker_id is not distinct from v_group.bookmaker_id and coalesce(q.total,q.handicap,'')=v_group.market_line and q.feed_type=v_group.feed_type
     and regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g')=regexp_replace(lower(btrim(s.selection_label)),'[^a-z0-9]+','','g')
     and not q.is_suspended and not q.is_stopped and q.received_at>=now()-interval '30 seconds'
     and (q.provider_updated_at is null or q.provider_updated_at>=now()-interval '60 seconds'));
 end loop;
 update app_private.yarnhub_football_markets m set status='suspended',auto_suspended=true,
  auto_suspend_reason='Provider odds missing, suspended or stale; automatic safety suspension.',updated_at=now()
 from app_private.yarnhub_football_fixtures f
 where f.id=m.fixture_id and m.odds_source='provider' and m.status='open' and m.provider_verified
  and (not exists(select 1 from app_private.yarnhub_football_market_selections s where s.market_id=m.id and s.is_active)
   or exists(select 1 from app_private.yarnhub_football_market_selections s where s.market_id=m.id and s.is_active
    and not exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
     where q.fixture_id=m.fixture_id and q.provider_key=f.provider_key
      and q.external_market_id::text||':'||coalesce(q.bookmaker_id::text,'unknown')||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
      and coalesce(q.external_odds_id::text,q.id::text)=s.provider_selection_id and q.decimal_odds=s.provider_decimal_odds
      and not q.is_suspended and not q.is_stopped and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
      and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
      and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds')))));
 get diagnostics v_suspended=row_count;
 return jsonb_build_object('success',true,'created',v_created,'opened',v_opened,'refreshed',v_refreshed,'suspended',v_suspended,'skipped',v_skipped,
  'note','Only complete, fresh and explicitly mapped provider markets are automatically opened.');
end;$function$

revoke all on function public.yarnhub_owner_football_auto_publish_provider_markets(integer) from public,anon;
grant execute on function public.yarnhub_owner_football_auto_publish_provider_markets(integer) to authenticated;
CREATE OR REPLACE FUNCTION public.yarnhub_provider_cron_settle(p_secret text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f record; leg record; b record; v_result text; v_line numeric; v_total integer:=0;
 v_legs_updated integer:=0;v_bets_settled integer:=0;v_paid bigint;v_wallet app_private.yarnhub_bonus_wallets%rowtype;
 v_pending integer;v_lost integer;v_won integer;v_void integer;v_odds numeric;v_status text;
 v_score text;v_parts text[];
begin
 if not public.yarnhub_provider_cron_authorized(p_secret) then raise exception 'Invalid scheduled provider credential' using errcode='insufficient_privilege'; end if;
 for f in
  select * from app_private.yarnhub_football_fixtures
  where provider_key='sportmonks' and match_status in ('finished','cancelled','abandoned')
   and result_status in ('awaiting','pending_review')
  order by starts_at limit 500
 loop
  if f.match_status='finished' and (f.home_score is null or f.away_score is null) then continue; end if;
  update app_private.yarnhub_football_fixtures set result_status='confirmed',
   result_source='Sportmonks official fixture feed',
   result_reason='Automatically confirmed from the provider final match state and score.',
   result_submitted_at=coalesce(result_submitted_at,now()),result_confirmed_at=now(),
   result_confirmed_by=null,is_suspended=true,updated_at=now()
  where id=f.id;
  v_total:=v_total+1;

  for leg in
   select l.id leg_id,l.bet_id,l.settlement_result,m.market_code,m.market_line,
    s.selection_key,s.selection_label
   from app_private.yarnhub_football_member_bet_legs l
   join app_private.yarnhub_football_markets m on m.id=l.market_id
   join app_private.yarnhub_football_market_selections s on s.id=l.selection_id
   where l.fixture_id=f.id and l.settlement_result='pending'
  loop
   v_result:=null;
   if f.match_status in ('cancelled','abandoned') then
    v_result:='void';
   else
    case leg.market_code
     when 'match_winner' then
      v_result:=case when f.home_score>f.away_score and leg.selection_key in ('home','1') then 'won'
       when f.home_score=f.away_score and leg.selection_key in ('draw','x') then 'won'
       when f.home_score<f.away_score and leg.selection_key in ('away','2') then 'won' else 'lost' end;
     when 'double_chance' then
      v_result:=case
       when f.home_score>f.away_score and leg.selection_key in ('home_draw','home_or_draw','1x','1_x','home_1x') then 'won'
       when f.home_score>f.away_score and leg.selection_key in ('home_away','home_or_away','12','1_2') then 'won'
       when f.home_score>f.away_score and leg.selection_key in ('draw_away','draw_or_away','x2','x_2') then 'lost'
       when f.home_score=f.away_score and leg.selection_key in ('home_draw','home_or_draw','1x','1_x','home_1x') then 'won'
       when f.home_score=f.away_score and leg.selection_key in ('home_away','home_or_away','12','1_2') then 'lost'
       when f.home_score=f.away_score and leg.selection_key in ('draw_away','draw_or_away','x2','x_2') then 'won'
       when f.home_score<f.away_score and leg.selection_key in ('home_draw','home_or_draw','1x','1_x','home_1x') then 'lost'
       when f.home_score<f.away_score and leg.selection_key in ('home_away','home_or_away','12','1_2') then 'won'
       when f.home_score<f.away_score and leg.selection_key in ('draw_away','draw_or_away','x2','x_2') then 'won'
       else null end;
     when 'over_under_goals' then
      begin
       v_line:=nullif(regexp_replace(coalesce(leg.market_line,''),'[^0-9.]','','g'),'')::numeric;
       if v_line is not null and leg.selection_key in ('over','more') then
        v_result:=case when f.home_score+f.away_score>v_line then 'won' else 'lost' end;
       elsif v_line is not null and leg.selection_key in ('under','less') then
        v_result:=case when f.home_score+f.away_score<v_line then 'won' else 'lost' end;
       end if;
      exception when others then v_result:=null;
      end;
     when 'both_teams_score' then
      v_result:=case
       when f.home_score>0 and f.away_score>0 and leg.selection_key in ('yes','both_yes','gg') then 'won'
       when (f.home_score=0 or f.away_score=0) and leg.selection_key in ('yes','both_yes','gg') then 'lost'
       when (f.home_score=0 or f.away_score=0) and leg.selection_key in ('no','both_no','ng') then 'won'
       when f.home_score>0 and f.away_score>0 and leg.selection_key in ('no','both_no','ng') then 'lost'
       else null end;
     when 'correct_score' then
      v_parts:=regexp_match(leg.selection_label,'([0-9]+)[[:space:]]*[-:][[:space:]]*([0-9]+)');
      if v_parts is not null then
       v_result:=case when v_parts[1]::integer=f.home_score and v_parts[2]::integer=f.away_score then 'won' else 'lost' end;
      end if;
     else v_result:=null;
    end case;
   end if;
   if v_result in ('won','lost','void') then
    update app_private.yarnhub_football_member_bet_legs set settlement_result=v_result,settled_at=now(),
     settlement_note='Automatic Sportmonks result settlement.' where id=leg.leg_id and settlement_result='pending';
    get diagnostics v_legs_updated=row_count;
   end if;
  end loop;

  for b in
   select bet.id,bet.user_id,bet.bet_reference,bet.stake_yc,bet.status
   from app_private.yarnhub_football_member_bets bet
   where bet.status='open' and exists(select 1 from app_private.yarnhub_football_member_bet_legs l
    where l.bet_id=bet.id and l.fixture_id=f.id)
   order by bet.placed_at for update of bet skip locked
  loop
   select count(*) filter(where settlement_result='pending'),
    count(*) filter(where settlement_result='lost'),
    count(*) filter(where settlement_result='won'),
    count(*) filter(where settlement_result='void'),
    coalesce(exp(sum(ln(case when settlement_result='void' then 1 else odds_snapshot end))
      filter(where settlement_result in ('won','void'))),1)
   into v_pending,v_lost,v_won,v_void,v_odds
   from app_private.yarnhub_football_member_bet_legs where bet_id=b.id;
   if v_pending>0 then continue; end if;
   if v_lost>0 then v_status:='lost';v_paid:=0;
   elsif v_won=0 and v_void>0 then v_status:='void';v_paid:=b.stake_yc;
   else v_status:='won';v_paid:=round(b.stake_yc*v_odds,0)::bigint; end if;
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
   update app_private.yarnhub_football_member_bets set status=v_status,payout_yc=v_paid,settled_at=now(),
    cashout_offer_yc=null,cashout_offer_expires_at=null,cashout_updated_at=now() where id=b.id and status='open';
   insert into app_private.yarnhub_football_member_bet_audit(bet_id,user_id,action,reason,actor_id,before_state,after_state)
   values(b.id,b.user_id,'bet_settled','Automatic Sportmonks provider settlement.',null,
    jsonb_build_object('status','open','stake_yc',b.stake_yc),
    jsonb_build_object('status',v_status,'payout_yc',v_paid,'winning_legs',v_won,'losing_legs',v_lost,'void_legs',v_void));
   insert into app_private.yarnhub_football_notification_outbox(user_id,fixture_id,notification_type,title,body,dedupe_key,payload)
   values(b.user_id,f.id,case when v_status='won' then 'bet_won' when v_status='lost' then 'bet_lost' else 'bet_settled' end,
    case when v_status='won' then 'YHbet won' when v_status='lost' then 'YHbet settled' else 'YHbet refunded' end,
    case when v_status='won' then 'Your bet '||b.bet_reference||' won. Payout: '||v_paid||' YC.'
     when v_status='lost' then 'Your bet '||b.bet_reference||' has been settled.'
     else 'Your bet '||b.bet_reference||' was voided. Stake refunded: '||v_paid||' YC.' end,
    'yhbet-settled:'||b.id::text,jsonb_build_object('bet_id',b.id,'status',v_status,'payout_yc',v_paid))
   on conflict(dedupe_key) do nothing;
   v_bets_settled:=v_bets_settled+1;
  end loop;
 end loop;
 return jsonb_build_object('success',true,'fixtures_result_confirmed',v_total,'legs_settled',v_legs_updated,'bets_settled',v_bets_settled);
end;$function$

revoke all on function public.yarnhub_provider_cron_settle(text) from public;
grant execute on function public.yarnhub_provider_cron_settle(text) to anon,authenticated;
CREATE OR REPLACE FUNCTION public.yarnhub_yhbet_cashout_offer(p_bet_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid:=auth.uid();b app_private.yarnhub_football_member_bets%rowtype;
 v_leg_count integer;v_valid_count integer;v_current_odds numeric;v_offer bigint;
begin
 if v_user is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 select * into b from app_private.yarnhub_football_member_bets where id=p_bet_id and user_id=v_user for update;
 if not found or b.status<>'open' then raise exception 'Only your open bets can request Cash Out.'; end if;
 if b.bet_type='bet_builder' then raise exception 'Cash Out is unavailable for Bet Builder at this stage.'; end if;
 select count(*),count(*) filter(where m.status='open' and m.provider_verified and s.is_active
  and s.offered_decimal_odds>1 and not f.is_suspended
  and ((f.is_live and f.match_status in ('live','half_time','extra_time','penalties'))
    or (not f.is_live and f.match_status in ('scheduled','not_started') and f.starts_at>now())))
 into v_leg_count,v_valid_count
 from app_private.yarnhub_football_member_bet_legs l
 join app_private.yarnhub_football_markets m on m.id=l.market_id
 join app_private.yarnhub_football_market_selections s on s.id=l.selection_id
 join app_private.yarnhub_football_fixtures f on f.id=l.fixture_id
 where l.bet_id=b.id and l.settlement_result='pending';
 if v_leg_count=0 or v_leg_count<>v_valid_count then
  update app_private.yarnhub_football_member_bets set cashout_offer_yc=null,cashout_offer_expires_at=null,cashout_updated_at=now() where id=b.id;
  return jsonb_build_object('available',false,'reason','Current provider prices are missing, stale or suspended.');
 end if;
 select exp(sum(ln(s.offered_decimal_odds))) into v_current_odds
 from app_private.yarnhub_football_member_bet_legs l
 join app_private.yarnhub_football_market_selections s on s.id=l.selection_id
 where l.bet_id=b.id and l.settlement_result='pending';
 if v_current_odds is null or v_current_odds<=1 then return jsonb_build_object('available',false,'reason','Current odds are not reliable.'); end if;
 v_offer:=least(b.potential_return_yc,greatest(0,floor(b.stake_yc*b.total_odds/v_current_odds)::bigint));
 if v_offer<1 then return jsonb_build_object('available',false,'reason','No positive Cash Out offer is currently available.'); end if;
 update app_private.yarnhub_football_member_bets set cashout_offer_yc=v_offer,
  cashout_offer_expires_at=now()+interval '20 seconds',cashout_updated_at=now() where id=b.id;
 if exists(select 1 from app_private.yarnhub_football_notification_preferences where user_id=v_user and cashout_available) then
  insert into app_private.yarnhub_football_notification_outbox(user_id,notification_type,title,body,dedupe_key,payload)
  values(v_user,'cashout_available','Cash Out available','A Cash Out offer is available for bet '||b.bet_reference||': '||v_offer||' YC.',
   'yhbet-cashout:'||b.id::text||':'||v_offer::text||':'||floor(extract(epoch from now())/60)::bigint,
   jsonb_build_object('bet_id',b.id,'offer_yc',v_offer))
  on conflict(dedupe_key) do nothing;
 end if;
 return jsonb_build_object('available',true,'offer_yc',v_offer,'expires_at',now()+interval '20 seconds');
end;$function$

revoke all on function public.yarnhub_yhbet_cashout_offer(uuid) from public,anon;
grant execute on function public.yarnhub_yhbet_cashout_offer(uuid) to authenticated;
CREATE OR REPLACE FUNCTION public.yarnhub_yhbet_cashout_accept(p_bet_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid:=auth.uid();b app_private.yarnhub_football_member_bets%rowtype;
 w app_private.yarnhub_bonus_wallets%rowtype;v_amount bigint;
begin
 if v_user is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 select * into b from app_private.yarnhub_football_member_bets where id=p_bet_id and user_id=v_user for update;
 if not found or b.status<>'open' then raise exception 'This bet is no longer open.'; end if;
 if b.cashout_offer_yc is null or b.cashout_offer_expires_at is null or b.cashout_offer_expires_at<=now() then
  raise exception 'Cash Out offer expired. Request a fresh offer.';
 end if;
 v_amount:=b.cashout_offer_yc;
 select * into w from app_private.yarnhub_bonus_wallets where user_id=v_user for update;
 if not found then raise exception 'YC wallet not found.'; end if;
 update app_private.yarnhub_bonus_wallets set balance=balance+v_amount,updated_at=now()
  where user_id=v_user returning * into w;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,
  balance_after,reference_id,metadata)
 values(v_user,'yarnhub_coins',v_amount,'bet_cashout','YHbet','yhbet-cashout:'||b.id::text,
  w.balance,b.id,jsonb_build_object('bet_reference',b.bet_reference,'cashout_offer_yc',v_amount));
 update app_private.yarnhub_football_member_bets set status='cashed_out',payout_yc=v_amount,settled_at=now(),
  cashout_offer_yc=null,cashout_offer_expires_at=null,cashout_updated_at=now() where id=b.id;
 insert into app_private.yarnhub_football_member_bet_audit(bet_id,user_id,action,reason,actor_id,before_state,after_state)
 values(b.id,v_user,'bet_cashed_out','Member accepted a valid Cash Out offer.',v_user,
  jsonb_build_object('status','open','offer_yc',v_amount),
  jsonb_build_object('status','cashed_out','payout_yc',v_amount,'wallet_balance_yc',w.balance));
 insert into app_private.yarnhub_football_notification_outbox(user_id,notification_type,title,body,dedupe_key,payload)
 values(v_user,'bet_settled','Bet cashed out','Your bet '||b.bet_reference||' was cashed out for '||v_amount||' YC.',
  'yhbet-cashout-accepted:'||b.id::text,jsonb_build_object('bet_id',b.id,'status','cashed_out','payout_yc',v_amount))
 on conflict(dedupe_key) do nothing;
 return jsonb_build_object('success',true,'status','cashed_out','payout_yc',v_amount,'wallet_balance_yc',w.balance);
end;$function$

revoke all on function public.yarnhub_yhbet_cashout_accept(uuid) from public,anon;
grant execute on function public.yarnhub_yhbet_cashout_accept(uuid) to authenticated;
CREATE OR REPLACE FUNCTION public.yarnhub_provider_cron_run(p_secret text, p_fixtures jsonb, p_details jsonb DEFAULT '[]'::jsonb, p_catalogue jsonb DEFAULT '[]'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_owner uuid;v_import jsonb;v_catalogue jsonb:='{}'::jsonb;v_detail jsonb;v_detail_count integer:=0;v_markets jsonb;v_settlement jsonb;
begin
 if not public.yarnhub_provider_cron_authorized(p_secret) then raise exception 'Invalid scheduled provider credential' using errcode='insufficient_privilege'; end if;
 if jsonb_typeof(coalesce(p_fixtures,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_fixtures,'[]'::jsonb))>500 then raise exception 'Invalid fixture batch'; end if;
 if jsonb_typeof(coalesce(p_details,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_details,'[]'::jsonb))>20 then raise exception 'Invalid provider details batch'; end if;
 if jsonb_typeof(coalesce(p_catalogue,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_catalogue,'[]'::jsonb))>1000 then raise exception 'Invalid provider catalogue batch'; end if;
 select owner_user_id into v_owner from app_private.yarnhub_football_provider_cron_config where id=true;
 if v_owner is null then raise exception 'Provider cron Owner identity is not configured'; end if;
 perform set_config('request.jwt.claim.sub',v_owner::text,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',v_owner::text,'role','authenticated')::text,true);
 if jsonb_array_length(coalesce(p_catalogue,'[]'::jsonb))>0 then
  select public.yarnhub_owner_football_ingest_market_catalog(p_catalogue) into v_catalogue;
 end if;
 select public.yarnhub_owner_import_football_fixtures('sportmonks',coalesce(p_fixtures,'[]'::jsonb),200) into v_import;
 for v_detail in select value from jsonb_array_elements(coalesce(p_details,'[]'::jsonb))
 loop
  perform public.yarnhub_owner_football_ingest_provider_details(
   (v_detail->>'external_fixture_id')::bigint,'sportmonks',
   coalesce(v_detail->'events','[]'::jsonb),
   coalesce(v_detail->'prematch_odds','[]'::jsonb),
   coalesce(v_detail->'inplay_odds','[]'::jsonb));
  v_detail_count:=v_detail_count+1;
 end loop;
 select public.yarnhub_owner_football_auto_publish_provider_markets(1000) into v_markets; select public.yarnhub_provider_cron_settle(p_secret) into v_settlement;
 return jsonb_build_object('success',true,'import',v_import,'catalogue',v_catalogue,
  'details_processed',v_detail_count,'automatic_market_operations',v_markets,'automatic_settlement',v_settlement);
end;$function$

revoke all on function public.yarnhub_provider_cron_run(text,jsonb,jsonb,jsonb) from public;
grant execute on function public.yarnhub_provider_cron_run(text,jsonb,jsonb,jsonb) to anon,authenticated;
