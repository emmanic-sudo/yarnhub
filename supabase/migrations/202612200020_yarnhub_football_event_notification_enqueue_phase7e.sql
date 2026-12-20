alter table app_private.yarnhub_football_notification_outbox drop constraint if exists yarnhub_football_notification_outbox_notification_type_check;
alter table app_private.yarnhub_football_notification_outbox add constraint yarnhub_football_notification_outbox_notification_type_check
check (notification_type = any(array['match_start','match_postponed','match_cancelled','match_rescheduled','bet_placed','bet_won','bet_lost','cashout_available','bet_settled']));

create or replace function app_private.yarnhub_football_enqueue_test_bet_notifications()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_type text; v_title text; v_body text; v_dedupe text;
begin
 if tg_op='INSERT' then
  insert into app_private.yarnhub_football_notification_outbox(user_id,fixture_id,notification_type,title,body,dedupe_key,payload)
  values(new.created_by,null,'bet_placed','Test bet placed','Reference '||new.bet_reference||' · Stake '||new.stake_yc::text||' YC · Odds '||new.total_odds::text,
   'bet_placed:'||new.id::text,jsonb_build_object('bet_id',new.id,'bet_reference',new.bet_reference,'href','owner.html'));
  return new;
 end if;
 if old.cashout_offer_yc is null and new.cashout_offer_yc is not null and new.status='open' then
  insert into app_private.yarnhub_football_notification_outbox(user_id,fixture_id,notification_type,title,body,dedupe_key,payload)
  values(new.created_by,null,'cashout_available','Cash Out available','Cash Out offer: '||new.cashout_offer_yc::text||' YC for bet '||new.bet_reference||'.',
   'cashout_available:'||new.id::text,jsonb_build_object('bet_id',new.id,'bet_reference',new.bet_reference,'href','owner.html'));
 end if;
 if old.status is distinct from new.status and new.status in ('won','lost','void','cashed_out') then
  v_type:=case when new.status='won' then 'bet_won' when new.status='lost' then 'bet_lost' else 'bet_settled' end;
  v_title:=case when new.status='won' then 'Test bet won' when new.status='lost' then 'Test bet lost' when new.status='cashed_out' then 'Test bet cashed out' else 'Test bet voided' end;
  v_body:='Reference '||new.bet_reference||' · Payout '||new.payout_yc::text||' YC.';
  v_dedupe:='bet_result:'||new.id::text;
  insert into app_private.yarnhub_football_notification_outbox(user_id,fixture_id,notification_type,title,body,dedupe_key,payload)
  values(new.created_by,null,v_type,v_title,v_body,v_dedupe,jsonb_build_object('bet_id',new.id,'bet_reference',new.bet_reference,'status',new.status,'payout_yc',new.payout_yc,'href','owner.html'))
  on conflict(dedupe_key) do nothing;
 end if;
 return new;
end;$function$;
drop trigger if exists yarnhub_football_test_bet_notifications on app_private.yarnhub_football_test_bets;
create trigger yarnhub_football_test_bet_notifications after insert or update on app_private.yarnhub_football_test_bets for each row execute function app_private.yarnhub_football_enqueue_test_bet_notifications();

create or replace function app_private.yarnhub_football_enqueue_fixture_update_notifications()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_type text; v_title text; v_body text; v_key text;
begin
 if new.match_status is not distinct from old.match_status and new.starts_at is not distinct from old.starts_at then return new; end if;
 if new.match_status='postponed' then v_type:='match_postponed';v_title:='Match postponed';v_body:=new.home_team_name||' vs '||new.away_team_name||' has been postponed.';
 elsif new.match_status in ('cancelled','abandoned') then v_type:='match_cancelled';v_title:='Match cancelled';v_body:=new.home_team_name||' vs '||new.away_team_name||' will not continue.';
 elsif old.match_status='postponed' and new.match_status='scheduled' and new.starts_at is distinct from old.starts_at then v_type:='match_rescheduled';v_title:='Match rescheduled';v_body:=new.home_team_name||' vs '||new.away_team_name||' has a new kickoff time: '||to_char(new.starts_at at time zone 'Africa/Lagos','DD Mon YYYY HH24:MI')||' WAT.';
 else return new; end if;
 v_key:='fixture-update:'||new.id::text||':'||v_type||':'||coalesce(new.updated_at::text,now()::text);
 insert into app_private.yarnhub_football_notification_outbox(user_id,fixture_id,notification_type,title,body,dedupe_key,payload)
 select oi.user_id,new.id,v_type,v_title,v_body,v_key||':'||oi.user_id::text,jsonb_build_object('fixture_id',new.id,'href','notifications.html')
 from app_private.yarnhub_football_match_opt_ins oi where oi.fixture_id=new.id and oi.notify_at_kickoff=true
 on conflict(dedupe_key) do nothing;
 return new;
end;$function$;
drop trigger if exists yarnhub_football_fixture_update_notifications on app_private.yarnhub_football_fixtures;
create trigger yarnhub_football_fixture_update_notifications after update of match_status,starts_at on app_private.yarnhub_football_fixtures for each row execute function app_private.yarnhub_football_enqueue_fixture_update_notifications();

create or replace function app_private.yarnhub_football_deliver_notifications(p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_row record; v_pref record; v_delivered integer:=0; v_suppressed integer:=0; v_failed integer:=0; v_message text; v_enabled boolean;
begin
 for v_row in select o.* from app_private.yarnhub_football_notification_outbox o where o.delivery_status in ('queued','failed') and o.next_attempt_at<=now() and o.attempt_count<5 order by o.created_at,o.id for update skip locked limit greatest(1,least(coalesce(p_limit,50),200))
 loop
  update app_private.yarnhub_football_notification_outbox set attempt_count=attempt_count+1,last_attempt_at=now(),last_error=null where id=v_row.id;
  select * into v_pref from app_private.yarnhub_football_notification_preferences p where p.user_id=v_row.user_id;
  v_enabled:=case when v_row.notification_type='bet_placed' then coalesce(v_pref.bet_placed,true) when v_row.notification_type in ('bet_won','bet_lost','bet_settled') then coalesce(v_pref.bet_won_lost,true) when v_row.notification_type='cashout_available' then coalesce(v_pref.cashout_available,true) else coalesce(v_pref.match_updates,true) end;
  if v_row.notification_type='match_start' then v_enabled:=v_enabled and exists(select 1 from app_private.yarnhub_football_match_opt_ins oi where oi.user_id=v_row.user_id and oi.fixture_id=v_row.fixture_id and oi.notify_at_kickoff=true); end if;
  if not coalesce(v_enabled,false) then update app_private.yarnhub_football_notification_outbox set delivery_status='skipped',delivered_at=now(),last_error='Suppressed by member notification preferences.' where id=v_row.id; v_suppressed:=v_suppressed+1; continue; end if;
  v_message:=left(coalesce(nullif(btrim(v_row.title),''),'Football Arena update')||case when nullif(btrim(v_row.body),'') is null then '' else ': '||btrim(v_row.body) end,2000);
  begin
   insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,comment_id,notification_type,message,is_read,created_at,football_outbox_id,link_url)
   values(v_row.user_id,null,null,null,'football_'||v_row.notification_type,v_message,false,v_row.created_at,v_row.id,
    case when length(coalesce(v_row.payload->>'href','')) between 1 and 300 and coalesce(v_row.payload->>'href','') ~ '^[A-Za-z0-9_./?=#&%-]+$' and left(v_row.payload->>'href',1)<>'/' then v_row.payload->>'href' else 'notifications.html' end)
   on conflict(football_outbox_id) where football_outbox_id is not null do nothing;
   update app_private.yarnhub_football_notification_outbox set delivery_status='sent',delivered_at=now(),last_error=null where id=v_row.id; v_delivered:=v_delivered+1;
  exception when others then
   update app_private.yarnhub_football_notification_outbox set delivery_status=case when attempt_count>=5 then 'failed' else 'queued' end,next_attempt_at=now()+make_interval(secs=>least(3600,30*(2^least(attempt_count,6))::integer)),last_error=left(sqlstate||': '||sqlerrm,500) where id=v_row.id; v_failed:=v_failed+1;
  end;
 end loop;
 update app_private.yarnhub_football_notification_outbox set delivery_status='failed',last_error=coalesce(last_error,'Maximum delivery attempts reached.') where delivery_status in ('queued','failed') and attempt_count>=5;
 return jsonb_build_object('delivered',v_delivered,'suppressed',v_suppressed,'failed',v_failed);
end;$function$;
revoke all on function app_private.yarnhub_football_deliver_notifications(integer) from public,anon,authenticated;