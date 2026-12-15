-- Serialize admin grant/revoke operations for the same member cosmetic.
-- This prevents concurrent grant/revoke requests from producing contradictory
-- ownership states or misleading duplicate audit events.

create or replace function public.yarnhub_admin_award_profile_cosmetic(
 p_recipient uuid,p_cosmetic_type text,p_cosmetic_id uuid,p_reason text
) returns jsonb
language plpgsql security definer set search_path=''
as $function$
declare
 v_actor uuid:=auth.uid();
 v_previous text;
 v_name text;
begin
 if v_actor is null or not app_private.yarnhub_is_profile_admin() then
   raise exception 'Administrator access required.' using errcode='insufficient_privilege';
 end if;
 if p_recipient is null or p_cosmetic_id is null or p_cosmetic_type not in ('frame','effect')
   or char_length(trim(coalesce(p_reason,''))) not between 1 and 1000 then
   raise exception 'Recipient, cosmetic, type and a valid reason are required.';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_recipient::text||':'||p_cosmetic_type||':'||p_cosmetic_id::text,0));
 if p_cosmetic_type='frame' then
   select frame_name into v_name from public.profile_frame_catalog
   where id=p_cosmetic_id and publication_status='published' and category in ('collectible','exclusive');
   if v_name is null then raise exception 'Frame is not available for admin award.'; end if;
   select ownership_status into v_previous from public.member_profile_frame_ownership
    where user_id=p_recipient and frame_id=p_cosmetic_id;
   if v_previous='owned' then raise exception 'Member already owns this frame.'; end if;
   insert into public.member_profile_frame_ownership(user_id,frame_id,ownership_status,awarded_at,revoked_at,award_reason,awarded_by)
   values(p_recipient,p_cosmetic_id,'owned',now(),null,trim(p_reason),v_actor)
   on conflict(user_id,frame_id) do update set ownership_status='owned',awarded_at=now(),
    revoked_at=null,award_reason=excluded.award_reason,awarded_by=v_actor;
 else
   select effect_name into v_name from public.profile_effect_catalog
   where id=p_cosmetic_id and publication_status='published' and award_class in ('collectible','exclusive');
   if v_name is null then raise exception 'Effect is not available for admin award.'; end if;
   select ownership_status into v_previous from public.member_profile_effect_ownership
    where user_id=p_recipient and effect_id=p_cosmetic_id;
   if v_previous='owned' then raise exception 'Member already owns this effect.'; end if;
   insert into public.member_profile_effect_ownership(user_id,effect_id,ownership_status,awarded_at,revoked_at,award_reason,awarded_by)
   values(p_recipient,p_cosmetic_id,'owned',now(),null,trim(p_reason),v_actor)
   on conflict(user_id,effect_id) do update set ownership_status='owned',awarded_at=now(),
    revoked_at=null,award_reason=excluded.award_reason,awarded_by=v_actor;
 end if;
 insert into public.profile_cosmetic_award_history(recipient_user_id,cosmetic_type,cosmetic_id,action,actor_user_id,reason,previous_status,resulting_status)
 values(p_recipient,p_cosmetic_type,p_cosmetic_id,'grant',v_actor,trim(p_reason),coalesce(v_previous,'none'),'owned');
 insert into public.profile_cosmetic_notifications(recipient_user_id,cosmetic_type,cosmetic_id,action,reason)
 values(p_recipient,p_cosmetic_type,p_cosmetic_id,'grant',trim(p_reason));
 return jsonb_build_object('success',true,'recipient_id',p_recipient,'cosmetic_type',p_cosmetic_type,'cosmetic_id',p_cosmetic_id,'name',v_name);
end;
$function$;

create or replace function public.yarnhub_admin_revoke_profile_cosmetic(
 p_recipient uuid,p_cosmetic_type text,p_cosmetic_id uuid,p_reason text
) returns jsonb
language plpgsql security definer set search_path=''
as $function$
declare
 v_actor uuid:=auth.uid();
 v_name text;
begin
 if v_actor is null or not app_private.yarnhub_is_profile_admin() then
   raise exception 'Administrator access required.' using errcode='insufficient_privilege';
 end if;
 if p_recipient is null or p_cosmetic_id is null or p_cosmetic_type not in ('frame','effect')
   or char_length(trim(coalesce(p_reason,''))) not between 1 and 1000 then
   raise exception 'Recipient, cosmetic, type and a valid reason are required.';
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_recipient::text||':'||p_cosmetic_type||':'||p_cosmetic_id::text,0));
 if p_cosmetic_type='frame' then
   update public.member_profile_frame_ownership set ownership_status='revoked',revoked_at=now()
   where user_id=p_recipient and frame_id=p_cosmetic_id and ownership_status='owned';
   if not found then raise exception 'Active frame ownership not found.'; end if;
   select frame_name into v_name from public.profile_frame_catalog where id=p_cosmetic_id;
 else
   update public.member_profile_effect_ownership set ownership_status='revoked',revoked_at=now()
   where user_id=p_recipient and effect_id=p_cosmetic_id and ownership_status='owned';
   if not found then raise exception 'Active effect ownership not found.'; end if;
   select effect_name into v_name from public.profile_effect_catalog where id=p_cosmetic_id;
 end if;
 insert into public.profile_cosmetic_award_history(recipient_user_id,cosmetic_type,cosmetic_id,action,actor_user_id,reason,previous_status,resulting_status)
 values(p_recipient,p_cosmetic_type,p_cosmetic_id,'revoke',v_actor,trim(p_reason),'owned','revoked');
 insert into public.profile_cosmetic_notifications(recipient_user_id,cosmetic_type,cosmetic_id,action,reason)
 values(p_recipient,p_cosmetic_type,p_cosmetic_id,'revoke',trim(p_reason));
 return jsonb_build_object('success',true,'recipient_id',p_recipient,'cosmetic_type',p_cosmetic_type,'cosmetic_id',p_cosmetic_id,'name',v_name);
end;
$function$;

revoke all on function public.yarnhub_admin_award_profile_cosmetic(uuid,text,uuid,text) from public,anon;
revoke all on function public.yarnhub_admin_revoke_profile_cosmetic(uuid,text,uuid,text) from public,anon;
grant execute on function public.yarnhub_admin_award_profile_cosmetic(uuid,text,uuid,text) to authenticated;
grant execute on function public.yarnhub_admin_revoke_profile_cosmetic(uuid,text,uuid,text) to authenticated;
