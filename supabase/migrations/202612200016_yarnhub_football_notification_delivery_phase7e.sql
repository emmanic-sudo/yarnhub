alter table app_private.yarnhub_football_notification_outbox
  add column if not exists attempt_count integer not null default 0,
  add column if not exists next_attempt_at timestamptz not null default now(),
  add column if not exists last_attempt_at timestamptz;
alter table app_private.yarnhub_shout_notifications
  add column if not exists football_outbox_id bigint,
  add column if not exists link_url text;
create unique index if not exists yarnhub_shout_notifications_football_outbox_uidx
  on app_private.yarnhub_shout_notifications(football_outbox_id)
  where football_outbox_id is not null;
create index if not exists yarnhub_football_notification_retry_idx
  on app_private.yarnhub_football_notification_outbox(next_attempt_at,created_at)
  where delivery_status in ('queued','failed');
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
  v_enabled:=case
   when v_row.notification_type ilike '%bet_placed%' then coalesce(v_pref.bet_placed,true)
   when v_row.notification_type ilike '%bet_won%' or v_row.notification_type ilike '%bet_lost%' or v_row.notification_type ilike '%settle%' then coalesce(v_pref.bet_won_lost,true)
   when v_row.notification_type ilike '%cashout%' then coalesce(v_pref.cashout_available,true)
   else coalesce(v_pref.match_updates,true) end;
  if v_row.notification_type ilike '%match_start%' or v_row.notification_type ilike '%kickoff%' then
   v_enabled:=v_enabled and exists(select 1 from app_private.yarnhub_football_match_opt_ins oi where oi.user_id=v_row.user_id and oi.fixture_id=v_row.fixture_id and oi.enabled=true);
  end if;
  if not coalesce(v_enabled,false) then
   update app_private.yarnhub_football_notification_outbox set delivery_status='suppressed',delivered_at=now(),last_error='Suppressed by member notification preferences.' where id=v_row.id;
   v_suppressed:=v_suppressed+1; continue;
  end if;
  v_message:=left(coalesce(nullif(btrim(v_row.title),''),'Football Arena update')||case when nullif(btrim(v_row.body),'') is null then '' else ': '||btrim(v_row.body) end,2000);
  begin
   insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,comment_id,notification_type,message,is_read,created_at,football_outbox_id,link_url)
   values(v_row.user_id,null,null,null,'football_'||left(regexp_replace(v_row.notification_type,'[^a-zA-Z0-9_]+','_','g'),80),v_message,false,v_row.created_at,v_row.id,
    case when coalesce(v_row.payload->>'href','') ~ '^[A-Za-z0-9_./?=#&%-]{1,300}$' and left(v_row.payload->>'href',1)<>'/' then v_row.payload->>'href' else 'notifications.html' end)
   on conflict(football_outbox_id) where football_outbox_id is not null do nothing;
   update app_private.yarnhub_football_notification_outbox set delivery_status='delivered',delivered_at=now(),last_error=null where id=v_row.id;
   v_delivered:=v_delivered+1;
  exception when others then
   update app_private.yarnhub_football_notification_outbox set delivery_status=case when attempt_count>=5 then 'failed' else 'queued' end,
    next_attempt_at=now()+make_interval(secs=>least(3600,30*(2^least(attempt_count,6))::integer)),last_error=left(sqlstate||': '||sqlerrm,500)
   where id=v_row.id;
   v_failed:=v_failed+1;
  end;
 end loop;
 update app_private.yarnhub_football_notification_outbox set delivery_status='failed',last_error=coalesce(last_error,'Maximum delivery attempts reached.')
 where delivery_status in ('queued','failed') and attempt_count>=5;
 return jsonb_build_object('delivered',v_delivered,'suppressed',v_suppressed,'failed',v_failed);
end;$function$;
revoke all on function app_private.yarnhub_football_deliver_notifications(integer) from public,anon,authenticated;
drop function if exists public.yarnhub_shout_notifications_list(integer);
create function public.yarnhub_shout_notifications_list(p_limit integer default 30)
returns table(id bigint,shout_id bigint,notification_type text,message text,is_read boolean,created_at timestamptz,actor_username text,actor_display_name text,link_url text)
language plpgsql security definer set search_path=''
as $function$
declare uid uuid:=auth.uid();
begin
 if uid is null then raise exception 'Sign in to view notifications.'; end if;
 return query select n.id,n.shout_id,n.notification_type,n.message,n.is_read,n.created_at,p.username,p.display_name,n.link_url
 from app_private.yarnhub_shout_notifications n left join public.profiles p on p.id=n.actor_id
 where n.recipient_id=uid order by n.created_at desc limit greatest(1,least(coalesce(p_limit,30),100));
end;$function$;
revoke all on function public.yarnhub_shout_notifications_list(integer) from public,anon;
grant execute on function public.yarnhub_shout_notifications_list(integer) to authenticated;
do $$ begin
 if exists(select 1 from cron.job where jobname='yarnhub-football-notification-delivery') then perform cron.unschedule('yarnhub-football-notification-delivery'); end if;
 perform cron.schedule('yarnhub-football-notification-delivery','* * * * *','select app_private.yarnhub_football_deliver_notifications(100);');
end $$;