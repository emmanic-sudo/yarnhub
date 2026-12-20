create or replace function app_private.yarnhub_football_deliver_notifications(p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_row record; v_pref record; v_delivered integer:=0; v_suppressed integer:=0; v_failed integer:=0; v_message text; v_enabled boolean;
begin
 for v_row in select o.* from app_private.yarnhub_football_notification_outbox o
  where o.delivery_status in ('queued','failed') and o.next_attempt_at<=now() and o.attempt_count<5
  order by o.created_at,o.id for update skip locked limit greatest(1,least(coalesce(p_limit,50),200))
 loop
  update app_private.yarnhub_football_notification_outbox set delivery_status='processing',attempt_count=attempt_count+1,last_attempt_at=now(),last_error=null where id=v_row.id;
  select * into v_pref from app_private.yarnhub_football_notification_preferences p where p.user_id=v_row.user_id;
  v_enabled:=case when v_row.notification_type='bet_placed' then coalesce(v_pref.bet_placed,true)
   when v_row.notification_type in ('bet_won','bet_lost','bet_settled') then coalesce(v_pref.bet_won_lost,true)
   when v_row.notification_type='cashout_available' then coalesce(v_pref.cashout_available,true)
   else coalesce(v_pref.match_updates,true) end;
  if v_row.notification_type='match_start' then v_enabled:=v_enabled and exists(select 1 from app_private.yarnhub_football_match_opt_ins oi where oi.user_id=v_row.user_id and oi.fixture_id=v_row.fixture_id and oi.enabled=true); end if;
  if not coalesce(v_enabled,false) then
   update app_private.yarnhub_football_notification_outbox set delivery_status='skipped',delivered_at=now(),last_error='Suppressed by member notification preferences.' where id=v_row.id;
   v_suppressed:=v_suppressed+1; continue;
  end if;
  v_message:=left(coalesce(nullif(btrim(v_row.title),''),'Football Arena update')||case when nullif(btrim(v_row.body),'') is null then '' else ': '||btrim(v_row.body) end,2000);
  begin
   insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,comment_id,notification_type,message,is_read,created_at,football_outbox_id,link_url)
   values(v_row.user_id,null,null,null,'football_'||v_row.notification_type,v_message,false,v_row.created_at,v_row.id,
    case when coalesce(v_row.payload->>'href','') ~ '^[A-Za-z0-9_./?=#&%-]{1,300}$' and left(v_row.payload->>'href',1)<>'/' then v_row.payload->>'href' else 'notifications.html' end)
   on conflict(football_outbox_id) where football_outbox_id is not null do nothing;
   update app_private.yarnhub_football_notification_outbox set delivery_status='sent',delivered_at=now(),last_error=null where id=v_row.id;
   v_delivered:=v_delivered+1;
  exception when others then
   update app_private.yarnhub_football_notification_outbox set delivery_status=case when attempt_count>=5 then 'failed' else 'queued' end,
    next_attempt_at=now()+make_interval(secs=>least(3600,30*(2^least(attempt_count,6))::integer)),last_error=left(sqlstate||': '||sqlerrm,500) where id=v_row.id;
   v_failed:=v_failed+1;
  end;
 end loop;
 update app_private.yarnhub_football_notification_outbox set delivery_status='failed',last_error=coalesce(last_error,'Maximum delivery attempts reached.') where delivery_status in ('queued','failed') and attempt_count>=5;
 return jsonb_build_object('delivered',v_delivered,'suppressed',v_suppressed,'failed',v_failed);
end;$function$;
revoke all on function app_private.yarnhub_football_deliver_notifications(integer) from public,anon,authenticated;