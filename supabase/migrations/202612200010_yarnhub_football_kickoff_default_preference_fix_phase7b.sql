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
 left join app_private.yarnhub_football_notification_preferences p on p.user_id=o.user_id
 where o.fixture_id=f.id and o.notify_at_kickoff and coalesce(p.match_updates,true)
 on conflict(dedupe_key) do nothing;
 get diagnostics v_count=row_count;
 return jsonb_build_object('success',true,'queued',v_count);
end;$function$;