begin;
alter table app_private.yarnhub_football_fixtures
 add column if not exists result_status text not null default 'awaiting',
 add column if not exists result_source text,
 add column if not exists result_reason text,
 add column if not exists result_submitted_at timestamptz,
 add column if not exists result_confirmed_at timestamptz,
 add column if not exists result_confirmed_by uuid;
alter table app_private.yarnhub_football_fixtures
 add constraint yarnhub_football_fixture_result_status_check
 check(result_status in ('awaiting','pending_review','confirmed','rejected'));

create table if not exists app_private.yarnhub_football_notification_preferences(
 user_id uuid primary key references auth.users(id) on delete cascade,
 bet_placed boolean not null default true,
 bet_won_lost boolean not null default true,
 cashout_available boolean not null default true,
 match_updates boolean not null default true,
 updated_at timestamptz not null default now()
);
create table if not exists app_private.yarnhub_football_match_opt_ins(
 user_id uuid not null references auth.users(id) on delete cascade,
 fixture_id uuid not null references app_private.yarnhub_football_fixtures(id) on delete cascade,
 notify_at_kickoff boolean not null default true,
 created_at timestamptz not null default now(),
 primary key(user_id,fixture_id)
);
create table if not exists app_private.yarnhub_football_notification_outbox(
 id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 fixture_id uuid references app_private.yarnhub_football_fixtures(id) on delete set null,
 notification_type text not null check(notification_type in ('match_start','match_postponed','match_cancelled','bet_placed','bet_won','bet_lost','cashout_available','bet_settled')),
 title text not null,
 body text not null,
 dedupe_key text not null unique,
 payload jsonb not null default '{}'::jsonb,
 delivery_status text not null default 'queued' check(delivery_status in ('queued','sent','failed','skipped')),
 created_at timestamptz not null default now(),
 delivered_at timestamptz,
 last_error text
);
create index if not exists yarnhub_football_notification_outbox_queue_idx
 on app_private.yarnhub_football_notification_outbox(delivery_status,created_at) where delivery_status='queued';
create index if not exists yarnhub_football_match_opt_ins_fixture_idx on app_private.yarnhub_football_match_opt_ins(fixture_id);

alter table app_private.yarnhub_football_notification_preferences enable row level security;
alter table app_private.yarnhub_football_match_opt_ins enable row level security;
alter table app_private.yarnhub_football_notification_outbox enable row level security;
revoke all on app_private.yarnhub_football_notification_preferences,app_private.yarnhub_football_match_opt_ins,app_private.yarnhub_football_notification_outbox from public,anon,authenticated;

create or replace function public.yarnhub_football_get_notification_preferences()
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare p app_private.yarnhub_football_notification_preferences%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign-in required' using errcode='insufficient_privilege'; end if;
 select * into p from app_private.yarnhub_football_notification_preferences where user_id=auth.uid();
 if not found then return jsonb_build_object('bet_placed',true,'bet_won_lost',true,'cashout_available',true,'match_updates',true); end if;
 return jsonb_build_object('bet_placed',p.bet_placed,'bet_won_lost',p.bet_won_lost,'cashout_available',p.cashout_available,'match_updates',p.match_updates);
end;$function$;

create or replace function public.yarnhub_football_update_notification_preferences(p_preferences jsonb)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v app_private.yarnhub_football_notification_preferences%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign-in required' using errcode='insufficient_privilege'; end if;
 if jsonb_typeof(p_preferences)<>'object' or exists(select 1 from jsonb_object_keys(p_preferences) k where k not in ('bet_placed','bet_won_lost','cashout_available','match_updates')) then raise exception 'Invalid notification preferences'; end if;
 insert into app_private.yarnhub_football_notification_preferences(user_id,bet_placed,bet_won_lost,cashout_available,match_updates,updated_at)
 values(auth.uid(),coalesce((p_preferences->>'bet_placed')::boolean,true),coalesce((p_preferences->>'bet_won_lost')::boolean,true),
 coalesce((p_preferences->>'cashout_available')::boolean,true),coalesce((p_preferences->>'match_updates')::boolean,true),now())
 on conflict(user_id) do update set bet_placed=excluded.bet_placed,bet_won_lost=excluded.bet_won_lost,
 cashout_available=excluded.cashout_available,match_updates=excluded.match_updates,updated_at=now()
 returning * into v;
 return jsonb_build_object('bet_placed',v.bet_placed,'bet_won_lost',v.bet_won_lost,'cashout_available',v.cashout_available,'match_updates',v.match_updates);
end;$function$;

create or replace function public.yarnhub_football_match_notification_opt_in(p_fixture_id uuid,p_enabled boolean)
returns jsonb language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null then raise exception 'Sign-in required' using errcode='insufficient_privilege'; end if;
 if p_fixture_id is null or p_enabled is null then raise exception 'Fixture and choice are required'; end if;
 if p_enabled then
  if not exists(select 1 from app_private.yarnhub_football_fixtures where id=p_fixture_id and is_approved and not is_suspended and starts_at>now()) then raise exception 'Only approved upcoming fixtures can be followed'; end if;
  insert into app_private.yarnhub_football_match_opt_ins(user_id,fixture_id,notify_at_kickoff) values(auth.uid(),p_fixture_id,true)
  on conflict(user_id,fixture_id) do update set notify_at_kickoff=true;
 else
  delete from app_private.yarnhub_football_match_opt_ins where user_id=auth.uid() and fixture_id=p_fixture_id;
 end if;
 return jsonb_build_object('success',true,'enabled',p_enabled);
end;$function$;

create or replace function public.yarnhub_owner_football_submit_fixture_result(
 p_fixture_id uuid,p_match_state text,p_home_score integer,p_away_score integer,p_source text,p_reason text
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare f app_private.yarnhub_football_fixtures%rowtype; v_state text:=lower(trim(coalesce(p_match_state,'')));
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if length(trim(coalesce(p_reason,'')))<3 or length(trim(coalesce(p_source,'')))<2 then raise exception 'Result source and reason are required'; end if;
 if v_state not in ('finished','postponed','abandoned','cancelled') then raise exception 'Unsupported final match state'; end if;
 if v_state='finished' and (p_home_score is null or p_away_score is null or p_home_score<0 or p_away_score<0) then raise exception 'Finished match requires valid final scores'; end if;
 if v_state<>'finished' and (p_home_score is not null or p_away_score is not null) then raise exception 'Non-finished match cannot carry a final score'; end if;
 select * into f from app_private.yarnhub_football_fixtures where id=p_fixture_id for update;
 if not found then raise exception 'Fixture not found'; end if;
 update app_private.yarnhub_football_fixtures set match_status=v_state,is_live=false,home_score=p_home_score,away_score=p_away_score,
 result_status='pending_review',result_source=trim(p_source),result_reason=trim(p_reason),result_submitted_at=now(),
 result_confirmed_at=null,result_confirmed_by=null,is_suspended=true,updated_by=auth.uid(),updated_at=now()
 where id=p_fixture_id;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,before_state,after_state)
 values(auth.uid(),'football_fixture_result_submitted',trim(p_reason),
 jsonb_build_object('match_status',f.match_status,'home_score',f.home_score,'away_score',f.away_score,'result_status',f.result_status),
 jsonb_build_object('match_status',v_state,'home_score',p_home_score,'away_score',p_away_score,'result_status','pending_review','source',trim(p_source)));
 return jsonb_build_object('success',true,'result_status','pending_review','match_status',v_state);
end;$function$;

create or replace function public.yarnhub_owner_football_review_fixture_result(
 p_fixture_id uuid,p_approve boolean,p_reason text
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare f app_private.yarnhub_football_fixtures%rowtype;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_approve is null or length(trim(coalesce(p_reason,'')))<3 then raise exception 'Decision and reason are required'; end if;
 select * into f from app_private.yarnhub_football_fixtures where id=p_fixture_id for update;
 if not found or f.result_status<>'pending_review' then raise exception 'Fixture has no pending result for review'; end if;
 update app_private.yarnhub_football_fixtures set result_status=case when p_approve then 'confirmed' else 'rejected' end,
 result_confirmed_at=case when p_approve then now() else null end,result_confirmed_by=case when p_approve then auth.uid() else null end,
 match_status=case when p_approve then f.match_status else 'result_rejected' end,
 updated_by=auth.uid(),updated_at=now() where id=p_fixture_id;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,before_state,after_state)
 values(auth.uid(),'football_fixture_result_review',trim(p_reason),
 jsonb_build_object('result_status','pending_review','match_status',f.match_status,'home_score',f.home_score,'away_score',f.away_score),
 jsonb_build_object('result_status',case when p_approve then 'confirmed' else 'rejected' end,'match_status',case when p_approve then f.match_status else 'result_rejected' end));
 return jsonb_build_object('success',true,'result_status',case when p_approve then 'confirmed' else 'rejected' end);
end;$function$;

create or replace function public.yarnhub_owner_football_queue_match_start_notifications(p_fixture_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare f app_private.yarnhub_football_fixtures%rowtype; v_count integer;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select * into f from app_private.yarnhub_football_fixtures where id=p_fixture_id;
 if not found or not f.is_approved or f.is_suspended or not f.is_live then raise exception 'Only approved, unsuspended live fixtures can trigger kickoff notifications'; end if;
 insert into app_private.yarnhub_football_notification_outbox(user_id,fixture_id,notification_type,title,body,dedupe_key,payload)
 select o.user_id,f.id,'match_start','Match started',f.home_team_name||' vs '||f.away_team_name||' has kicked off.',
 'match-start:'||f.id::text||':'||o.user_id::text,jsonb_build_object('fixture_id',f.id,'home_team',f.home_team_name,'away_team',f.away_team_name)
 from app_private.yarnhub_football_match_opt_ins o
 join app_private.yarnhub_football_notification_preferences p on p.user_id=o.user_id
 where o.fixture_id=f.id and o.notify_at_kickoff and p.match_updates
 on conflict(dedupe_key) do nothing;
 get diagnostics v_count=row_count;
 return jsonb_build_object('success',true,'queued',v_count);
end;$function$;

revoke all on function public.yarnhub_football_get_notification_preferences() from public,anon;
revoke all on function public.yarnhub_football_update_notification_preferences(jsonb) from public,anon;
revoke all on function public.yarnhub_football_match_notification_opt_in(uuid,boolean) from public,anon;
revoke all on function public.yarnhub_owner_football_submit_fixture_result(uuid,text,integer,integer,text,text) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_review_fixture_result(uuid,boolean,text) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_queue_match_start_notifications(uuid) from public,anon,authenticated;
grant execute on function public.yarnhub_football_get_notification_preferences() to authenticated;
grant execute on function public.yarnhub_football_update_notification_preferences(jsonb) to authenticated;
grant execute on function public.yarnhub_football_match_notification_opt_in(uuid,boolean) to authenticated;
grant execute on function public.yarnhub_owner_football_submit_fixture_result(uuid,text,integer,integer,text,text) to authenticated;
grant execute on function public.yarnhub_owner_football_review_fixture_result(uuid,boolean,text) to authenticated;
grant execute on function public.yarnhub_owner_football_queue_match_start_notifications(uuid) to authenticated;
commit;