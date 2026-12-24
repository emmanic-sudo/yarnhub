-- Source-preserved non-football/non-YHBet public YarnHub routines.
CREATE OR REPLACE FUNCTION public.yarnhub_activate_profile_design(p_design_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid := auth.uid();
 v_new_config jsonb;
 v_previous_id uuid;
 v_previous_config jsonb := '{}'::jsonb;
 v_now timestamptz := clock_timestamp();
 v_frame_id uuid;
 v_asset_id uuid;
 v_effect_id uuid;
 v_other_effect_id uuid;
 v_category text;
 v_award_class text;
 v_publication_status text;
 v_categories text[] := array[]::text[];
 v_background_preset text;
 v_background_asset_id uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 if not app_private.yarnhub_has_active_profile_premium(v_uid) then
   raise exception 'An active CL Premium membership is required.' using errcode='insufficient_privilege';
 end if;

 perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 918273));

 select s.active_design_id into v_previous_id
 from public.profile_customization_state s
 where s.user_id=v_uid
 for update;

 if v_previous_id = p_design_id then
   return jsonb_build_object('success',true,'active_design_id',p_design_id,'already_active',true,'recovery_saved',false);
 end if;

 select d.design_config into v_new_config
 from public.profile_customization_designs d
 where d.id=p_design_id and d.user_id=v_uid;
 if not found then raise exception 'Saved design not found.'; end if;

 if coalesce(v_new_config->>'layout','classic') not in ('classic','compact','expanded') then raise exception 'Invalid profile layout.'; end if;
 if v_new_config ? 'accent_color' and (v_new_config->>'accent_color') !~ '^#[0-9A-Fa-f]{6}$' then raise exception 'Invalid accent colour.'; end if;

 v_background_preset := nullif(v_new_config->>'background_preset','');
 v_background_asset_id := nullif(v_new_config->>'background_asset_id','')::uuid;
 if v_background_preset is not null and v_background_preset not in ('emerald','royal_gold','forest','midnight') then
   raise exception 'Invalid background preset.';
 end if;
 if v_background_preset is null and v_background_asset_id is null then
   raise exception 'Choose a background preset or upload a personal background.';
 end if;

 if v_background_asset_id is not null and not exists(
   select 1 from public.profile_customization_assets a
   where a.id=v_background_asset_id and a.user_id=v_uid and a.asset_type='background'
 ) then raise exception 'The selected background upload does not belong to this member.'; end if;

 v_asset_id:=nullif(v_new_config->>'cover_asset_id','')::uuid;
 if v_asset_id is not null and not exists(select 1 from public.profile_customization_assets a where a.id=v_asset_id and a.user_id=v_uid and a.asset_type='cover') then raise exception 'The selected cover upload does not belong to this member.'; end if;

 v_frame_id:=nullif(v_new_config->>'frame_id','')::uuid;
 if v_frame_id is not null then
   select category,publication_status into v_category,v_publication_status from public.profile_frame_catalog where id=v_frame_id;
   if not found or v_publication_status='draft' then raise exception 'The selected frame is not available.'; end if;
   if not (v_category='starter' and v_publication_status='published')
      and not exists(select 1 from public.member_profile_frame_ownership o where o.user_id=v_uid and o.frame_id=v_frame_id and o.ownership_status='owned') then
     raise exception 'You do not own the selected frame.';
   end if;
 end if;

 if v_new_config ? 'effect_ids' then
   if jsonb_typeof(v_new_config->'effect_ids')<>'array' then raise exception 'Effect selections must be a list.'; end if;
   if jsonb_array_length(v_new_config->'effect_ids')>5 then raise exception 'A maximum of five effects can be selected.'; end if;
   for v_effect_id in select value::uuid from jsonb_array_elements_text(v_new_config->'effect_ids') loop
     select category,award_class,publication_status into v_category,v_award_class,v_publication_status from public.profile_effect_catalog where id=v_effect_id;
     if not found or v_publication_status='draft' then raise exception 'One selected effect is not available.'; end if;
     if not (v_award_class='starter' and v_publication_status='published')
        and not exists(select 1 from public.member_profile_effect_ownership o where o.user_id=v_uid and o.effect_id=v_effect_id and o.ownership_status='owned') then
       raise exception 'You do not own one of the selected effects.';
     end if;
     if v_category=any(v_categories) then raise exception 'Only one active effect per category is allowed.'; end if;
     v_categories:=array_append(v_categories,v_category);
     for v_other_effect_id in select value::uuid from jsonb_array_elements_text(v_new_config->'effect_ids') where value::uuid<>v_effect_id loop
       if not exists(select 1 from public.profile_effect_compatibility c where c.is_compatible and
         ((c.effect_id=v_effect_id and c.compatible_effect_id=v_other_effect_id)
          or (c.effect_id=v_other_effect_id and c.compatible_effect_id=v_effect_id))) then
         raise exception 'The selected effects cannot be combined.';
       end if;
     end loop;
   end loop;
 end if;

 if v_previous_id is not null then
   select d.design_config into v_previous_config
   from public.profile_customization_designs d
   where d.id=v_previous_id and d.user_id=v_uid;
   v_previous_config:=coalesce(v_previous_config,'{}'::jsonb);
 end if;

 insert into public.profile_customization_recovery(user_id,previous_design_id,previous_design_config,activated_design_id,activated_at)
 values(v_uid,v_previous_id,coalesce(v_previous_config,'{}'::jsonb),p_design_id,v_now);

 insert into public.profile_customization_state(user_id,active_design_id,activated_at,updated_at)
 values(v_uid,p_design_id,v_now,v_now)
 on conflict(user_id) do update set active_design_id=excluded.active_design_id,activated_at=excluded.activated_at,updated_at=excluded.updated_at;

 return jsonb_build_object('success',true,'active_design_id',p_design_id,'activated_at',v_now,'recovery_saved',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_admin_award_profile_cosmetic(p_recipient uuid, p_cosmetic_type text, p_cosmetic_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

CREATE OR REPLACE FUNCTION public.yarnhub_admin_bulk_award_profile_cosmetic(p_recipient_ids uuid[], p_cosmetic_type text, p_cosmetic_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_id uuid;
 v_results jsonb:='[]'::jsonb;
 v_result jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_profile_admin() then
   raise exception 'Administrator access required.' using errcode='insufficient_privilege';
 end if;
 if coalesce(array_length(p_recipient_ids,1),0)=0 or array_length(p_recipient_ids,1)>500 then
   raise exception 'Select between 1 and 500 recipients.';
 end if;
 foreach v_id in array (select array_agg(distinct x) from unnest(p_recipient_ids) x where x is not null) loop
   begin
     v_result:=public.yarnhub_admin_award_profile_cosmetic(v_id,p_cosmetic_type,p_cosmetic_id,p_reason);
     v_results:=v_results||jsonb_build_array(v_result||jsonb_build_object('status','success'));
   exception when others then
     v_results:=v_results||jsonb_build_array(jsonb_build_object('recipient_id',v_id,'status','error','message',sqlerrm));
   end;
 end loop;
 return jsonb_build_object('results',v_results,'total',jsonb_array_length(v_results));
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_admin_create_community_goal(p_title text, p_description text, p_target_points integer, p_ends_at timestamp with time zone, p_community_reward text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid;
begin
 if auth.uid() is null or not app_private.yarnhub_is_profile_admin() then raise exception 'Only YarnHub admins can create community goals'; end if;
 insert into public.yarnhub_community_goals(title,description,target_points,ends_at,community_reward,created_by)
 values(trim(p_title),coalesce(p_description,''),p_target_points,p_ends_at,coalesce(p_community_reward,''),auth.uid()) returning id into v_id;
 return v_id;
end;$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_admin_revoke_profile_cosmetic(p_recipient uuid, p_cosmetic_type text, p_cosmetic_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

CREATE OR REPLACE FUNCTION public.yarnhub_admin_set_immortal(p_user_id uuid, p_action text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_actor uuid:=auth.uid();
 v_award_id uuid;
begin
 if v_actor is null or not app_private.yarnhub_is_profile_admin() then
   raise exception 'Administrator access required.' using errcode='insufficient_privilege';
 end if;
 if p_user_id is null or p_action not in ('grant','revoke')
   or char_length(trim(coalesce(p_reason,''))) not between 1 and 1000 then
   raise exception 'Member, action and a valid reason are required.';
 end if;
 if p_action='grant' then
   if exists(select 1 from public.yarnhub_special_status_awards a
     where a.user_id=p_user_id and a.status_name='Immortal' and a.is_active) then
     raise exception 'This member already has active Immortal status.';
   end if;
   insert into public.yarnhub_special_status_awards(user_id,status_name,is_active,awarded_by,award_reason)
   values(p_user_id,'Immortal',true,v_actor,trim(p_reason)) returning id into v_award_id;
 else
   select id into v_award_id from public.yarnhub_special_status_awards
   where user_id=p_user_id and status_name='Immortal' and is_active for update;
   if v_award_id is null then raise exception 'No active Immortal status exists for this member.'; end if;
   update public.yarnhub_special_status_awards
   set is_active=false,revoked_by=v_actor,revocation_reason=trim(p_reason),revoked_at=now()
   where id=v_award_id;
 end if;
 insert into public.yarnhub_special_status_history(user_id,status_name,action,actor_user_id,reason)
 values(p_user_id,'Immortal',p_action,v_actor,trim(p_reason));
 insert into public.profile_cosmetic_notifications(recipient_user_id,cosmetic_type,cosmetic_id,action,reason)
 values(p_user_id,'status',v_award_id,p_action,trim(p_reason));
 return jsonb_build_object('success',true,'user_id',p_user_id,'status','Immortal','action',p_action,'award_id',v_award_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_apply_crop_boost(p_plot_id uuid, p_boost_type text, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 raise exception 'Crop boosts have been permanently removed from YarnHub Farm. Planting and crop growth are free.';
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_apply_sale_boost(p_inventory_id uuid, p_boost_type text, p_idempotency_key uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 raise exception 'Crop boosts have been permanently removed from YarnHub Farm. Harvests must follow their normal selling timers.';
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_before_user_created_ip_limit(event jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  raw_ip text;
  normalized_ip text;
  ip_digest text;
  allowed boolean := false;
begin
  raw_ip := event->'metadata'->>'ip_address';

  if raw_ip is null or btrim(raw_ip) = '' then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'http_code', 403,
        'message', 'We could not verify your network. Please try again later.'
      )
    );
  end if;

  begin
    normalized_ip := host(raw_ip::inet);
  exception when others then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'http_code', 403,
        'message', 'We could not verify your network. Please try again later.'
      )
    );
  end;

  ip_digest := encode(extensions.digest(convert_to(normalized_ip, 'UTF8'), 'sha256'), 'hex');

  insert into private.yarnhub_signup_ip_limits as limits (ip_hash, last_signup_attempt_at)
  values (ip_digest, now())
  on conflict (ip_hash) do update
    set last_signup_attempt_at = excluded.last_signup_attempt_at
    where limits.last_signup_attempt_at <= now() - interval '24 hours'
  returning true into allowed;

  if coalesce(allowed, false) then
    return '{}'::jsonb;
  end if;

  return jsonb_build_object(
    'error', jsonb_build_object(
      'http_code', 429,
      'message', 'An account has already been registered from this network recently. Please wait 24 hours before creating another YarnHub account.'
    )
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_buy_farm_animal(p_animal_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  v_farm public.yarnhub_farms%rowtype;
  v_animal public.yarnhub_animal_catalog%rowtype;
begin
  if v_uid is null then raise exception 'Sign in first.'; end if;
  select * into v_farm from public.yarnhub_farms where user_id=v_uid for update;
  if v_farm.id is null then raise exception 'Create your farm first.'; end if;
  select * into v_animal from public.yarnhub_animal_catalog where animal_key=p_animal_key and active;
  if v_animal.animal_key is null then raise exception 'Animal is unavailable.'; end if;
  if v_farm.level < v_animal.unlock_level then raise exception 'Unlock this animal at Farm Level %.',v_animal.unlock_level; end if;
  if exists(select 1 from public.yarnhub_farm_animals where user_id=v_uid) then raise exception 'You can own only one animal at a time. Sell your current animal first.'; end if;
  if v_farm.available_fp < v_animal.price_fp then raise exception 'Not enough Farm Points.'; end if;

  update public.yarnhub_farms
    set available_fp=available_fp-v_animal.price_fp,updated_at=now()
    where id=v_farm.id;

  -- Care is available immediately after purchase. The first production
  -- waiting period begins only after all three care actions are completed.
  insert into public.yarnhub_farm_animals(
    user_id,animal_key,production_stage,stage_available_at,
    food_given,water_given,medicine_given,product_ready
  )
  values(v_uid,p_animal_key,1,null,false,false,false,false);

  return jsonb_build_object(
    'ok',true,
    'message',v_animal.animal_name||' purchased successfully. You can give food, water and medicine immediately.'
  );
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_can_message_member(p_username text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid();
 v_recipient uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_recipient from public.profiles p
 where lower(p.username)=lower(trim(coalesce(p_username,''))) limit 1;
 if v_recipient is null then return false; end if;
 return app_private.yarnhub_can_message(v_uid,v_recipient);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_cancel_farm_telegram(p_telegram_id uuid)
 RETURNS TABLE(result_status text, refunded_fp bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid:=auth.uid(); v_row public.yarnhub_farm_telegrams%rowtype;
begin
 if v_user is null then raise exception 'Please sign in.'; end if;
 select * into v_row from public.yarnhub_farm_telegrams where id=p_telegram_id for update;
 if not found or v_row.sender_user_id<>v_user then raise exception 'Telegram not found or not yours.'; end if;
 if v_row.status<>'pending' then raise exception 'Only a pending Telegram can be cancelled.'; end if;
 update public.yarnhub_farm_telegrams set status='cancelled' where id=p_telegram_id;
 update public.yarnhub_farms set available_fp=available_fp+v_row.fp_amount,updated_at=pg_catalog.clock_timestamp() where id=v_row.sender_farm_id;
 return query select 'cancelled'::text,v_row.fp_amount;
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_care_for_animal(p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_animal public.yarnhub_farm_animals%rowtype; v_done integer;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 if p_action is null or p_action not in ('food','water','medicine') then raise exception 'Choose food, water or medicine.'; end if;
 select * into v_animal from public.yarnhub_farm_animals where user_id=v_uid for update;
 if v_animal.id is null then raise exception 'You do not own an animal yet.'; end if;
 if v_animal.product_ready then raise exception 'Collect your product to start another cycle.'; end if;
 if v_animal.stage_available_at is not null and v_animal.stage_available_at>now() then raise exception 'The care stage is still counting down.'; end if;
 if (p_action='food' and v_animal.food_given) or (p_action='water' and v_animal.water_given) or (p_action='medicine' and v_animal.medicine_given) then raise exception 'You have already completed this care action for this stage.'; end if;
 update public.yarnhub_farm_animals set food_given=food_given or p_action='food',water_given=water_given or p_action='water',medicine_given=medicine_given or p_action='medicine',updated_at=now() where id=v_animal.id returning * into v_animal;
 v_done := (v_animal.food_given::integer+v_animal.water_given::integer+v_animal.medicine_given::integer);
 if v_done=3 and v_animal.production_stage=1 then
  update public.yarnhub_farm_animals set production_stage=2,stage_available_at=now()+interval '12 hours',food_given=false,water_given=false,medicine_given=false,updated_at=now() where id=v_animal.id;
 elsif v_done=3 and v_animal.production_stage=2 then
  update public.yarnhub_farm_animals set product_ready=true,stage_available_at=null,updated_at=now() where id=v_animal.id;
 end if;
 return jsonb_build_object('ok',true,'stage',v_animal.production_stage,'care_completed',v_done,'product_ready',v_done=3 and v_animal.production_stage=2,'next_stage_at',case when v_done=3 then now()+interval '12 hours' else v_animal.stage_available_at end);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_claim_bonus(p_user_id uuid)
 RETURNS TABLE(ok boolean, balance integer, next_available_at timestamp with time zone, wait_seconds integer)
 LANGUAGE sql
 SET search_path TO ''
AS $function$ select * from app_private.yarnhub_claim_bonus(p_user_id); $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_claim_gold(p_user_id uuid)
 RETURNS TABLE(ok boolean, balance bigint, next_available_at timestamp with time zone, wait_seconds integer)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select * from app_private.yarnhub_claim_gold(p_user_id); $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_close_support_ticket(p_ticket_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := auth.uid(); v_ticket public.yarnhub_support_tickets%rowtype;
begin
 if v_uid is null then raise exception 'Please sign in.'; end if;
 select * into v_ticket from public.yarnhub_support_tickets where id=p_ticket_id for update;
 if not found then raise exception 'Ticket not found.'; end if;
 if v_ticket.user_id <> v_uid and not public.yarnhub_is_support_staff() then raise exception 'You do not have access to this ticket.'; end if;
 update public.yarnhub_support_tickets set status='closed',closed_at=now(),updated_at=now() where id=p_ticket_id;
 return true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_announce(p_club_id uuid, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_count integer; v_cost integer; v_wallet app_private.yarnhub_bonus_wallets%rowtype; v_id uuid:=gen_random_uuid(); v_club uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select id into v_club from public.yarnhub_clubs where id=p_club_id and owner_id=v_uid and status='active' for update;
 if not found then raise exception 'Only the club owner can message all members'; end if;
 if length(btrim(coalesce(p_body,''))) not between 1 and 2000 then raise exception 'Message must be 1–2,000 characters'; end if;
 select count(*) into v_count from public.yarnhub_club_members where club_id=p_club_id and status='active';
 if v_count<1 then raise exception 'This club has no active members'; end if;
 v_cost:=v_count*200;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,updated_at) values(v_uid,0,now()) on conflict(user_id) do nothing;
 select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=v_uid for update;
 if v_wallet.balance<v_cost then raise exception 'You need % Credits to message all % members',v_cost,v_count; end if;
 update app_private.yarnhub_bonus_wallets set balance=balance-v_cost,updated_at=now() where user_id=v_uid;
 insert into public.yarnhub_club_announcements(id,club_id,sender_id,body,recipient_count,credits_charged) values(v_id,p_club_id,v_uid,btrim(p_body),v_count,v_cost);
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(v_uid,'credits',-v_cost,'debit','club_announcement','club-announcement-'||v_id::text);
 return jsonb_build_object('announcement_id',v_id,'recipients',v_count,'credits_charged',v_cost);
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_create(p_name text, p_description text DEFAULT ''::text, p_category text DEFAULT 'General'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_club uuid := gen_random_uuid(); v_wallet app_private.yarnhub_bonus_wallets%rowtype;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 if not exists(select 1 from public.yarnhub_member_rank_progress rp where rp.user_id=v_uid and rp.current_rank>=4) then raise exception 'Rank 4 (Active Member) is required to create a club'; end if;
 if length(btrim(coalesce(p_name,''))) not between 3 and 40 then raise exception 'Club name must be 3–40 characters'; end if;
 if length(coalesce(p_description,''))>600 then raise exception 'Description is too long'; end if;
 if length(btrim(coalesce(p_category,''))) not between 2 and 32 then raise exception 'Choose a valid club category'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,updated_at) values(v_uid,0,now()) on conflict(user_id) do nothing;
 select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=v_uid for update;
 if v_wallet.balance<100000 then raise exception 'You need 100,000 Credits to create a club'; end if;
 update app_private.yarnhub_bonus_wallets set balance=balance-100000,updated_at=now() where user_id=v_uid;
 insert into public.yarnhub_clubs(id,owner_id,name,description,category) values(v_club,v_uid,btrim(p_name),coalesce(p_description,''),btrim(p_category));
 insert into public.yarnhub_club_members(club_id,user_id,role,status) values(v_club,v_uid,'owner','active');
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(v_uid,'credits',-100000,'debit','club_creation','club-create-'||v_club::text);
 return v_club;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_create_post(p_club_id uuid, p_body text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_id uuid:=gen_random_uuid(); v_club uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select id into v_club from public.yarnhub_clubs where id=p_club_id and status='active' for update;
 if not found then raise exception 'Club not found'; end if;
 if not exists(select 1 from public.yarnhub_club_members where club_id=p_club_id and user_id=v_uid and status='active') then raise exception 'Join this club before posting'; end if;
 if length(btrim(coalesce(p_body,''))) not between 1 and 4000 then raise exception 'Post must be 1–4,000 characters'; end if;
 insert into public.yarnhub_club_posts(id,club_id,author_id,body) values(v_id,p_club_id,v_uid,btrim(p_body));
 return v_id;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_create_topic(p_club_id uuid, p_title text, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_wallet app_private.yarnhub_bonus_wallets%rowtype; v_count integer; v_cost integer; v_topic uuid:=gen_random_uuid(); v_start timestamptz; v_next timestamptz; v_club uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select id into v_club from public.yarnhub_clubs where id=p_club_id and status='active' for update;
 if not found then raise exception 'Club not found'; end if;
 if not exists(select 1 from public.yarnhub_club_members where club_id=p_club_id and user_id=v_uid and status='active') then raise exception 'Join this club before creating a topic'; end if;
 if length(btrim(coalesce(p_title,''))) not between 4 and 100 then raise exception 'Topic title must be 4–100 characters'; end if;
 if length(btrim(coalesce(p_body,''))) not between 1 and 8000 then raise exception 'Topic message must be 1–8,000 characters'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,updated_at) values(v_uid,0,now()) on conflict(user_id) do nothing;
 select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=v_uid for update;
 v_start:=date_trunc('month',now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos';
 v_next:=v_start+interval '1 month';
 select count(*) into v_count from public.yarnhub_club_topics where author_id=v_uid and created_at>=v_start and created_at<v_next;
 v_cost:=case when v_count<5 then 200 else 500000 end;
 if v_wallet.balance<v_cost then raise exception 'You need % Credits to publish this topic',v_cost; end if;
 update app_private.yarnhub_bonus_wallets set balance=balance-v_cost,updated_at=now() where user_id=v_uid;
 insert into public.yarnhub_club_topics(id,club_id,author_id,title,body) values(v_topic,p_club_id,v_uid,btrim(p_title),btrim(p_body));
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(v_uid,'credits',-v_cost,'debit','club_topic','club-topic-'||v_topic::text);
 return jsonb_build_object('topic_id',v_topic,'credits_charged',v_cost,'monthly_topics_used',v_count+1,'monthly_topics_remaining',greatest(0,4-v_count));
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_join(p_club_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_club uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select id into v_club from public.yarnhub_clubs where id=p_club_id and status='active' for update;
 if not found then raise exception 'Club not found'; end if;
 insert into public.yarnhub_club_members(club_id,user_id,role,status,joined_at,updated_at)
 values(p_club_id,v_uid,'member','active',now(),now())
 on conflict(club_id,user_id) do update set status='active',role=case when public.yarnhub_club_members.role='owner' then 'owner' else 'member' end,joined_at=now(),updated_at=now()
 where public.yarnhub_club_members.status='left';
 if not exists(select 1 from public.yarnhub_club_members where club_id=p_club_id and user_id=v_uid and status='active') then
   if exists(select 1 from public.yarnhub_club_members where club_id=p_club_id and user_id=v_uid and status='kicked') then raise exception 'You were removed from this club and cannot rejoin'; end if;
 end if;
 return true;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_kick_member(p_club_id uuid, p_member_id uuid, p_reason text DEFAULT ''::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_club uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select id into v_club from public.yarnhub_clubs where id=p_club_id and owner_id=v_uid for update;
 if not found then raise exception 'Only the club owner can remove members'; end if;
 if p_member_id=v_uid then raise exception 'The owner cannot remove themselves'; end if;
 update public.yarnhub_club_members set status='kicked',updated_at=now() where club_id=p_club_id and user_id=p_member_id and status='active' and role<>'owner';
 if not found then raise exception 'Active member not found'; end if;
 insert into public.yarnhub_club_member_removals(club_id,member_id,removed_by,reason) values(p_club_id,p_member_id,v_uid,left(coalesce(p_reason,''),300));
 return true;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_leave(p_club_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_club uuid;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select id into v_club from public.yarnhub_clubs where id=p_club_id for update;
 if not found then raise exception 'Club not found'; end if;
 if exists(select 1 from public.yarnhub_clubs where id=p_club_id and owner_id=v_uid) then raise exception 'Club owners cannot leave their own club'; end if;
 update public.yarnhub_club_members set status='left',updated_at=now() where club_id=p_club_id and user_id=v_uid and status='active';
 if not found then raise exception 'You are not an active member of this club'; end if;
 return true;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_like_topic(p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_club uuid; v_author uuid; v_liked timestamptz; v_count integer;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select club_id,author_id into v_club,v_author from public.yarnhub_club_topics where id=p_topic_id;
 if v_club is null then raise exception 'Topic not found'; end if;
 if v_author=v_uid then raise exception 'You cannot like your own topic'; end if;
 perform 1 from public.yarnhub_clubs where id=v_club and status='active' for update;
 if not found then raise exception 'Club not found'; end if;
 if not exists(select 1 from public.yarnhub_club_members where club_id=v_club and user_id=v_uid and status='active') then raise exception 'Join this club to like its topics'; end if;
 select liked_at into v_liked from public.yarnhub_club_topic_likes where topic_id=p_topic_id and user_id=v_uid for update;
 if found and v_liked>now()-interval '23 hours' then
   select count(*) into v_count from public.yarnhub_club_topic_likes where topic_id=p_topic_id and liked_at>now()-interval '23 hours';
   return jsonb_build_object('liked',true,'already_liked',true,'active_likes',v_count,'next_like_at',v_liked+interval '23 hours');
 end if;
 insert into public.yarnhub_club_topic_likes(topic_id,user_id,liked_at) values(p_topic_id,v_uid,now())
 on conflict(topic_id,user_id) do update set liked_at=excluded.liked_at;
 select count(*) into v_count from public.yarnhub_club_topic_likes where topic_id=p_topic_id and liked_at>now()-interval '23 hours';
 return jsonb_build_object('liked',true,'already_liked',false,'active_likes',v_count,'next_like_at',now()+interval '23 hours');
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_club_topic_allowance()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_start timestamptz; v_next timestamptz; v_count integer; v_cost integer;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 v_start:=date_trunc('month',now() at time zone 'Africa/Lagos') at time zone 'Africa/Lagos';
 v_next:=v_start+interval '1 month';
 select count(*) into v_count from public.yarnhub_club_topics where author_id=v_uid and created_at>=v_start and created_at<v_next;
 v_cost:=case when v_count<5 then 200 else 500000 end;
 return jsonb_build_object('monthly_topics_used',v_count,'next_topic_cost',v_cost,'lower_price_topics_remaining',greatest(0,5-v_count),'resets_at',v_next);
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_collect_animal_product()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_animal public.yarnhub_farm_animals%rowtype; v_catalog public.yarnhub_animal_catalog%rowtype;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 select * into v_animal from public.yarnhub_farm_animals where user_id=v_uid for update;
 if v_animal.id is null or not v_animal.product_ready then raise exception 'Your product is not ready yet.'; end if;
 select * into v_catalog from public.yarnhub_animal_catalog where animal_key=v_animal.animal_key;
 insert into public.yarnhub_animal_inventory(user_id,animal_key,product_quantity) values(v_uid,v_animal.animal_key,1)
 on conflict(user_id,animal_key) do update set product_quantity=public.yarnhub_animal_inventory.product_quantity+1,updated_at=now();
 update public.yarnhub_farm_animals set production_stage=1,stage_available_at=now()+interval '12 hours',food_given=false,water_given=false,medicine_given=false,product_ready=false,updated_at=now() where id=v_animal.id;
 return jsonb_build_object('ok',true,'product_name',v_catalog.product_name,'message',v_catalog.product_name||' collected. The next 24-hour production circle has started.');
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_confession_moderation_queue()
 RETURNS TABLE(id uuid, body text, category text, created_at timestamp with time zone, author_username text, author_display_name text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not public.yarnhub_is_support_staff() then
  raise exception 'Staff access required.';
 end if;
 return query
 select c.id,c.body,c.category,c.created_at,p.username,p.display_name
 from public.yarnhub_confessions c
 join app_private.yarnhub_confession_authors a on a.confession_id=c.id
 left join public.profiles p on p.id=a.author_user_id
 where c.status='pending'
 order by c.created_at asc
 limit 50;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_confession_reaction_summary(p_confession_ids uuid[])
 RETURNS TABLE(confession_id uuid, heart_count bigint, hug_count bigint, relatable_count bigint, my_reaction text)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select c.id,
  count(r.id) filter (where r.reaction='heart')::bigint,
  count(r.id) filter (where r.reaction='hug')::bigint,
  count(r.id) filter (where r.reaction='relatable')::bigint,
  max(r.reaction) filter (where r.user_id=auth.uid())
 from public.yarnhub_confessions c
 left join public.yarnhub_confession_reactions r on r.confession_id=c.id
 where c.id=any(coalesce(p_confession_ids,'{}'::uuid[]))
 and c.status='approved' and c.expires_at>now()
 group by c.id;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_convert_animal_products(p_animal_key text, p_quantity integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_catalog public.yarnhub_animal_catalog%rowtype; v_inventory public.yarnhub_animal_inventory%rowtype; v_coins bigint;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 if p_quantity is null or p_quantity<=0 then raise exception 'Enter a valid quantity.'; end if;
 select * into v_catalog from public.yarnhub_animal_catalog where animal_key=p_animal_key and active;
 if v_catalog.animal_key is null then raise exception 'Product type unavailable.'; end if;
 select * into v_inventory from public.yarnhub_animal_inventory where user_id=v_uid and animal_key=p_animal_key for update;
 if v_inventory.product_quantity<p_quantity then raise exception 'You do not have enough products.'; end if;
 v_coins := p_quantity::bigint*v_catalog.product_gold_coins;
 update public.yarnhub_animal_inventory set product_quantity=product_quantity-p_quantity,updated_at=now() where user_id=v_uid and animal_key=p_animal_key;
 insert into app_private.yarnhub_gold_wallets(user_id,balance) values(v_uid,0) on conflict(user_id) do nothing;
 update app_private.yarnhub_gold_wallets set balance=balance+v_coins,updated_at=now() where user_id=v_uid;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(v_uid,'gold_coins',v_coins,'animal_product_conversion','Animal product conversion: '||v_catalog.product_name,'animal-convert-'||gen_random_uuid()::text);
 return jsonb_build_object('ok',true,'gold_coins',v_coins,'message',p_quantity||' '||v_catalog.product_name||' converted into '||v_coins||' Gold Coins.');
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_convert_gc_to_yc(p_gc_amount bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_gc app_private.yarnhub_gold_wallets%rowtype;
  v_yc app_private.yarnhub_bonus_wallets%rowtype;
  v_rate numeric;
  v_yc_amount bigint;
  v_ref uuid := gen_random_uuid();
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  if p_gc_amount is null or p_gc_amount<1 then raise exception 'Enter at least 1 GC'; end if;

  select gc_to_yc_rate into v_rate from app_private.yarnhub_economy_settings where id=1;
  if v_rate<>trunc(v_rate) then raise exception 'The configured conversion rate is invalid'; end if;
  v_yc_amount := p_gc_amount*v_rate::bigint;

  insert into app_private.yarnhub_gold_wallets(user_id,balance,next_available_at)
  values(v_user,0,now()) on conflict(user_id) do nothing;
  insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at)
  values(v_user,0,now()) on conflict(user_id) do nothing;

  perform 1 from app_private.yarnhub_gold_wallets where user_id=v_user for update;
  perform 1 from app_private.yarnhub_bonus_wallets where user_id=v_user for update;

  select * into v_gc from app_private.yarnhub_gold_wallets where user_id=v_user;
  select * into v_yc from app_private.yarnhub_bonus_wallets where user_id=v_user;

  if v_yc.wallet_frozen then raise exception 'Your YC wallet is temporarily frozen'; end if;
  if v_gc.balance<p_gc_amount then raise exception 'Insufficient Gold Coins'; end if;

  update app_private.yarnhub_gold_wallets set balance=balance-p_gc_amount,updated_at=now()
  where user_id=v_user returning * into v_gc;
  update app_private.yarnhub_bonus_wallets set balance=balance+v_yc_amount,updated_at=now()
  where user_id=v_user returning * into v_yc;

  insert into app_private.yarnhub_wallet_transactions
    (user_id,currency,amount,transaction_type,source,source_key,balance_after,reference_id,metadata)
  values
    (v_user,'gold_coins',-p_gc_amount,'conversion_out','GC to YC conversion',v_ref::text||'-gc',v_gc.balance,v_ref,
      jsonb_build_object('converted_to_yc',v_yc_amount,'rate',v_rate)),
    (v_user,'yarnhub_coins',v_yc_amount,'conversion_in','GC to YC conversion',v_ref::text||'-yc',v_yc.balance,v_ref,
      jsonb_build_object('converted_from_gc',p_gc_amount,'rate',v_rate));

  return jsonb_build_object('success',true,'gc_spent',p_gc_amount,'yc_received',v_yc_amount,
    'gc_balance',v_gc.balance,'yc_balance',v_yc.balance,'rate',v_rate);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_create_daily_question(p_question text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid;
begin
 if auth.uid() is null or not public.yarnhub_is_support_staff() then raise exception 'Staff access required.'; end if;
 if char_length(btrim(coalesce(p_question,''))) not between 8 and 500 then raise exception 'Question must be 8 to 500 characters.'; end if;
 if exists(select 1 from public.yarnhub_daily_questions where status='active' and expires_at>now()) then raise exception 'There is already an active Question of the Day. It expires automatically before another can be published.'; end if;
 insert into public.yarnhub_daily_questions(question,created_by,published_at,expires_at)
 values(btrim(p_question),auth.uid(),now(),now()+interval '24 hours') returning id into v_id;
 return v_id;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_delete_expired_confessions()
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_deleted bigint;
begin
 delete from public.yarnhub_confessions
 where status='approved' and expires_at is not null and expires_at<=now();
 get diagnostics v_deleted=row_count;
 return v_deleted;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_enforce_moment_daily_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare n integer;
begin
 if auth.uid() is null or new.user_id is distinct from auth.uid() then raise exception 'Sign in is required to share a moment.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
 select count(*) into n from app_private.yarnhub_moment_submission_log
 where user_id=auth.uid() and created_at>now()-interval '24 hours';
 if n>=3 then raise exception 'You can share up to 3 moments every 24 hours.'; end if;
 new.created_at=now();
 new.expires_at=now()+interval '7 days';
 new.status='active';
 insert into app_private.yarnhub_moment_submission_log(user_id) values(auth.uid());
 return new;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_expire_daily_questions()
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_count bigint;
begin
 update public.yarnhub_daily_questions set status='expired'
 where status='active' and expires_at<=now();
 get diagnostics v_count=row_count;
 return v_count;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_expire_farm_telegrams()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_t record;
  v_count integer := 0;
begin
  for v_t in
    select t.id,t.sender_farm_id,t.fp_amount
    from public.yarnhub_farm_telegrams t
    where t.status='pending' and t.expires_at<=pg_catalog.clock_timestamp()
    for update skip locked
  loop
    update public.yarnhub_farm_telegrams
    set status='expired',responded_at=pg_catalog.clock_timestamp()
    where id=v_t.id and status='pending';
    if found then
      update public.yarnhub_farms
      set available_fp=available_fp+v_t.fp_amount,updated_at=pg_catalog.clock_timestamp()
      where id=v_t.sender_farm_id;
      v_count:=v_count+1;
    end if;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_game_enter_room(p_room_slug text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); prof record; role_name text:='member';
begin
 if uid is null then raise exception 'Sign in required'; end if;
 if p_room_slug not in ('jack-n-mate','online-cricket','yarnhub-poker','rock-paper-scissors') then raise exception 'Unknown game room'; end if;
 select username,display_name into prof from public.profiles where id=uid;
 select role into role_name from app_private.yarnhub_platform_roles where user_id=uid;
 if role_name is null then
  if exists(select 1 from app_private.forum_staff_roles where user_id=uid and role='admin') then role_name:='admin';
  elsif exists(select 1 from app_private.forum_staff_roles where user_id=uid and role='moderator') then role_name:='moderator';
  else role_name:='member'; end if;
 end if;
 return jsonb_build_object('username',prof.username,'display_name',prof.display_name,'role',role_name);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_active_profile_design(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid();
 v_member_id uuid;
 v_design_id uuid;
 v_design_name text;
 v_config jsonb;
 v_activated_at timestamptz;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p
 where lower(p.username)=lower(trim(coalesce(p_username,''))) limit 1;
 if v_member_id is null then return jsonb_build_object('active',false,'reason','not_found'); end if;
 if exists(select 1 from public.user_blocks b where
   (b.blocker_id=v_uid and b.blocked_id=v_member_id)
   or (b.blocker_id=v_member_id and b.blocked_id=v_uid)) then
   return jsonb_build_object('active',false,'reason','blocked');
 end if;
 if not app_private.yarnhub_has_active_profile_premium(v_member_id) then
   return jsonb_build_object('active',false,'reason','premium_inactive');
 end if;
 select s.active_design_id,s.activated_at,d.design_name,d.design_config
 into v_design_id,v_activated_at,v_design_name,v_config
 from public.profile_customization_state s
 left join public.profile_customization_designs d on d.id=s.active_design_id and d.user_id=s.user_id
 where s.user_id=v_member_id;
 if v_design_id is null or v_config is null then
   return jsonb_build_object('active',false,'reason','default');
 end if;
 return jsonb_build_object('active',true,'user_id',v_member_id,'design_id',v_design_id,
   'design_name',v_design_name,'design_config',v_config,'activated_at',v_activated_at);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_bonus_status(p_user_id uuid)
 RETURNS TABLE(balance bigint, next_available_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or auth.uid()<>p_user_id then
  raise exception 'You may only view your own YarnHub Coins balance';
 end if;
 return query select w.balance,w.next_available_at
 from app_private.yarnhub_bonus_wallets w where w.user_id=p_user_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_community_goal_data()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_goals jsonb; v_admin boolean;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 v_admin:=app_private.yarnhub_is_profile_admin();
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',g.id,'title',g.title,'description',g.description,'target_points',g.target_points,
  'starts_at',g.starts_at,'ends_at',g.ends_at,'status',g.status,'community_reward',g.community_reward,
  'created_at',g.created_at,'completed_at',g.completed_at,
  'total_points',coalesce(t.total_points,0),'contributors',coalesce(t.contributors,0),
  'my_points',coalesce(m.my_points,0),
  'leaderboard',coalesce(t.leaders,'[]'::jsonb)
 ) order by case g.status when 'active' then 0 when 'completed' then 1 else 2 end,g.created_at desc),'[]'::jsonb)
 into v_goals
 from public.yarnhub_community_goals g
 left join lateral (
  select sum(c.points)::integer total_points,count(distinct c.user_id)::integer contributors,
   (select jsonb_agg(jsonb_build_object('username',p.username,'display_name',p.display_name,'points',z.points) order by z.points desc) from (
    select user_id,sum(points)::integer points from public.yarnhub_goal_contributions where goal_id=g.id group by user_id order by sum(points) desc limit 10
   ) z join public.profiles p on p.id=z.user_id) leaders
  from public.yarnhub_goal_contributions c where c.goal_id=g.id
 ) t on true
 left join lateral (select sum(points)::integer my_points from public.yarnhub_goal_contributions where goal_id=g.id and user_id=auth.uid()) m on true;
 return jsonb_build_object('is_admin',v_admin,'goals',v_goals);
end;$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_farm_achievements(p_username text DEFAULT NULL::text)
 RETURNS TABLE(achievement_key text, title text, description text, badge_icon text, earned boolean, earned_at timestamp with time zone, progress_value bigint, target_value bigint)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_target uuid; v_self boolean;
begin
  if (select auth.uid()) is null then raise exception 'Sign in to view farm achievements.'; end if;
  if p_username is null or pg_catalog.btrim(p_username)='' then
    v_target := (select auth.uid());
  else
    select id into v_target from public.profiles where username=pg_catalog.lower(pg_catalog.btrim(p_username));
    if v_target is null then raise exception 'Member not found.'; end if;
  end if;
  v_self := v_target=(select auth.uid());
  if not v_self and exists(select 1 from public.user_blocks b where
    (b.blocker_id=(select auth.uid()) and b.blocked_id=v_target)
    or (b.blocker_id=v_target and b.blocked_id=(select auth.uid()))) then
    raise exception 'This profile is unavailable because of a block.';
  end if;
  return query
  with definitions(achievement_key,title,description,badge_icon,target_value) as (
    values
    ('first_harvest','First Harvest','Sell your first crop successfully.','🌱',1::bigint),
    ('ten_harvests','Active Farmer','Complete 10 successful harvest sales.','🧺',10::bigint),
    ('level_100','Farming Expert','Reach Farm Level 100.','🌿',100::bigint),
    ('level_500','Master Farmer','Reach Farm Level 500.','🏅',500::bigint),
    ('watermelon_harvest','Watermelon King','Successfully harvest Watermelon.','🍉',1::bigint),
    ('millionaire_farmer','Millionaire Farmer','Earn 1,000,000 Lifetime Farm Points.','💰',1000000::bigint),
    ('level_1000','Legendary Farmer','Reach Farm Level 1,000.','👑',1000::bigint)
  ),
  stats as (
    select f.user_id,f.level,f.lifetime_fp,
      (select count(*) from app_private.yarnhub_farm_harvest_sales s where s.user_id=f.user_id)::bigint as sales,
      exists(select 1 from app_private.yarnhub_farm_harvest_sales s where s.user_id=f.user_id and s.crop_key='watermelon') as watermelon
    from public.yarnhub_farms f where f.user_id=v_target
  )
  select d.achievement_key,d.title,d.description,d.badge_icon,
    (a.achievement_key is not null),a.earned_at,
    case d.achievement_key
      when 'first_harvest' then coalesce(st.sales,0)
      when 'ten_harvests' then coalesce(st.sales,0)
      when 'level_100' then coalesce(st.level,0)::bigint
      when 'level_500' then coalesce(st.level,0)::bigint
      when 'level_1000' then coalesce(st.level,0)::bigint
      when 'millionaire_farmer' then coalesce(st.lifetime_fp,0)
      when 'watermelon_harvest' then case when coalesce(st.watermelon,false) then 1 else 0 end
      else 0
    end::bigint,d.target_value
  from definitions d
  left join stats st on true
  left join app_private.yarnhub_farm_achievements a on a.user_id=v_target and a.achievement_key=d.achievement_key
  where v_self or a.achievement_key is not null
  order by case when a.achievement_key is not null then 0 else 1 end,d.achievement_key;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_farm_leaderboard()
 RETURNS TABLE(rank bigint, user_id uuid, username text, display_name text, country text, farm_name text, farm_level integer, available_fp bigint, lifetime_fp bigint, harvest_count bigint, today_farm_sale_points integer, badges jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with harvest_totals as (
    select s.farm_id,count(*)::bigint as sales from app_private.yarnhub_farm_harvest_sales s group by s.farm_id
  ),
  today_points as (
    select p.user_id,p.farm_sale_points from app_private.yarnhub_member_day_points p
    where p.competition_date=(pg_catalog.now() at time zone 'utc')::date
  ),
  ranked as (
    select row_number() over (
      order by f.lifetime_fp desc,f.level desc,coalesce(h.sales,0) desc,f.created_at asc,f.id
    ) as position,
    f.user_id,pr.username,pr.display_name,pr.country,f.farm_name,f.level,f.available_fp,
    f.lifetime_fp,coalesce(h.sales,0)::bigint as harvest_count,
    coalesce(tp.farm_sale_points,0)::integer as today_farm_sale_points
    from public.yarnhub_farms f join public.profiles pr on pr.id=f.user_id
    left join harvest_totals h on h.farm_id=f.id
    left join today_points tp on tp.user_id=f.user_id
    where (select auth.uid()) is not null and pr.username is distinct from 'system_1'
  )
  select r.position,r.user_id,r.username,r.display_name,r.country,r.farm_name,r.level,
    r.available_fp,r.lifetime_fp,r.harvest_count,r.today_farm_sale_points,coalesce(b.badges,'[]'::jsonb)
  from ranked r
  left join lateral (
    select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('key',a.achievement_key,'title',d.title,'icon',d.badge_icon) order by a.earned_at) as badges
    from app_private.yarnhub_farm_achievements a
    join (values
      ('first_harvest','First Harvest','🌱'),('ten_harvests','Active Farmer','🧺'),
      ('level_100','Farming Expert','🌿'),('level_500','Master Farmer','🏅'),
      ('watermelon_harvest','Watermelon King','🍉'),('millionaire_farmer','Millionaire Farmer','💰'),
      ('level_1000','Legendary Farmer','👑')
    ) as d(achievement_key,title,badge_icon) on d.achievement_key=a.achievement_key
    where a.user_id=r.user_id
  ) b on true
  where r.position<=100 or r.user_id=(select auth.uid())
  order by r.position;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_farm_news()
 RETURNS TABLE(id uuid, title text, body text, category text, author_name text, created_at timestamp with time zone, expires_at timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select n.id,n.title,n.body,n.category,n.author_name,n.created_at,n.expires_at
  from public.yarnhub_farm_news n
  where n.expires_at > now()
  order by n.created_at desc
  limit 100;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_farm_telegram_target(p_exclude_user_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(id uuid, username text, display_name text, avatar_url text, member_number bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Please sign in to view a Telegram recipient.'; end if;
  return query
  select p.id, p.username, p.display_name, p.avatar_url, p.member_number
  from public.profiles p
  where p.id <> v_user
    and (p_exclude_user_id is null or p.id <> p_exclude_user_id)
  order by pg_catalog.random()
  limit 1;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_gold_status(p_user_id uuid)
 RETURNS TABLE(balance bigint, next_available_at timestamp with time zone)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select w.balance,w.next_available_at from app_private.yarnhub_gold_wallets w where w.user_id=p_user_id; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_harvest_inventory()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid(); v_items jsonb;
begin
  if v_user is null then raise exception 'Please sign in to view your farm inventory.'; end if;
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
    'id',i.id,'crop_key',i.crop_key,'reward_fp',i.reward_fp,'harvested_at',i.harvested_at,
    'sell_available_at',i.sell_available_at,'sold_at',i.sold_at,
    'seconds_until_sale',greatest(0,ceil(extract(epoch from (i.sell_available_at-pg_catalog.clock_timestamp())))::integer)
  ) order by i.created_at desc),'[]'::jsonb)
  into v_items from app_private.yarnhub_farm_harvest_inventory i where i.user_id=v_user;
  return pg_catalog.jsonb_build_object('items',v_items);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_longest_online_ranking()
 RETURNS TABLE(user_id uuid)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid());
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 return query
 select rp.user_id
 from public.yarnhub_member_rank_progress rp
 join public.profiles p on p.id=rp.user_id
 where rp.active_seconds>0
   and lower(p.username)<>'system_1'
 order by rp.active_seconds desc, rp.user_id
 limit 50;
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_day_leaderboard()
 RETURNS TABLE(rank bigint, user_id uuid, username text, display_name text, country text, total_points integer, credit_claim_points integer, gold_claim_points integer)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select row_number() over(order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id),
  p.user_id,pr.username,pr.display_name,pr.country,(p.total_points+p.farm_sale_points)::integer,p.credit_claim_points,p.gold_claim_points
 from app_private.yarnhub_member_day_points p join public.profiles pr on pr.id=p.user_id
 where p.competition_date=(now() at time zone 'Africa/Lagos')::date and p.user_id<>(select id from public.profiles where username='system_1')
 order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id limit 10;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_day_page(p_page integer DEFAULT 1)
 RETURNS TABLE(rank bigint, user_id uuid, username text, display_name text, country text, total_points integer, total_members bigint, total_pages integer, current_page integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_page integer:=greatest(coalesce(p_page,1),1); v_total bigint;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select count(*) into v_total from app_private.yarnhub_member_day_points points
 where points.competition_date=(now() at time zone 'Africa/Lagos')::date and points.user_id<>(select sp.id from public.profiles sp where sp.username='system_1');
 v_page:=least(v_page,greatest(1,ceil(v_total::numeric/10)::integer));
 return query with ranked as(
  select row_number() over(order by(points.total_points+points.farm_sale_points) desc,points.updated_at asc,points.user_id) row_rank,
   mp.id,mp.username,mp.display_name,mp.country,(points.total_points+points.farm_sale_points)::integer combined_points
  from app_private.yarnhub_member_day_points points join public.profiles mp on mp.id=points.user_id
  where points.competition_date=(now() at time zone 'Africa/Lagos')::date and points.user_id<>(select sp.id from public.profiles sp where sp.username='system_1')
 )
 select ranked.row_rank,ranked.id,ranked.username,ranked.display_name,ranked.country,ranked.combined_points,v_total,
  greatest(1,ceil(v_total::numeric/10)::integer),v_page
 from ranked where ranked.row_rank>(v_page-1)*10 and ranked.row_rank<=v_page*10 order by ranked.row_rank;
end;$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_friends(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid();
 v_member_id uuid;
 v_result jsonb;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p
 where lower(p.username)=lower(trim(coalesce(p_username,''))) limit 1;
 if v_member_id is null then return '[]'::jsonb; end if;
 if exists(select 1 from public.user_blocks b where
   (b.blocker_id=v_uid and b.blocked_id=v_member_id)
   or (b.blocker_id=v_member_id and b.blocked_id=v_uid)) then
   return '[]'::jsonb;
 end if;
 select coalesce(jsonb_agg(jsonb_build_object(
   'id',friend.id,'username',friend.username,'display_name',friend.username,
   'country',friend.country,'avatar_url',friend.avatar_url,
   'friendship_since',fr.created_at,'rank_level',coalesce(rp.current_rank,1),
   'rank_name',coalesce(rd.rank_name,'Newbie'),
   'is_immortal',exists(select 1 from public.yarnhub_special_status_awards sa
      where sa.user_id=friend.id and sa.status_name='Immortal' and sa.is_active),
   'rank_badge_bucket',rb.storage_bucket,'rank_badge_path',rb.storage_path,
   'immortal_badge_bucket',ib.storage_bucket,'immortal_badge_path',ib.storage_path
 ) order by fr.created_at desc),'[]'::jsonb)
 into v_result
 from public.friend_requests fr
 join public.profiles friend on friend.id=case when fr.requester_id=v_member_id then fr.recipient_id else fr.requester_id end
 left join public.yarnhub_member_rank_progress rp on rp.user_id=friend.id
 left join public.yarnhub_rank_definitions rd on rd.level=coalesce(rp.current_rank,1)
 left join public.yarnhub_status_badge_assets rb on rb.level=coalesce(rp.current_rank,1)
 left join public.yarnhub_special_status_badge_assets ib on ib.status_name='Immortal'
 where fr.status='accepted'
   and (fr.requester_id=v_member_id or fr.recipient_id=v_member_id)
   and friend.id<>v_member_id
   and not exists(select 1 from public.user_blocks b where
     (b.blocker_id=v_member_id and b.blocked_id=friend.id)
     or (b.blocker_id=friend.id and b.blocked_id=v_member_id));
 return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_presence(p_user_ids uuid[])
 RETURNS TABLE(user_id uuid, is_online boolean, last_seen_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'Sign in required';
  end if;
  return query
  select rp.user_id,
         coalesce(rp.last_heartbeat_at >= clock_timestamp() - interval '45 seconds', false) as is_online,
         rp.last_heartbeat_at
  from public.yarnhub_member_rank_progress rp
  where rp.user_id = any(coalesce(p_user_ids, array[]::uuid[]));
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_profile(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_viewer uuid:=auth.uid();
 v_member public.profiles%rowtype;
 v_details public.member_profile_details%rowtype;
 v_settings jsonb;
 v_result_details jsonb:='{}'::jsonb;
 v_key text;
 v_visibility text;
 v_is_friend boolean:=false;
 v_is_following boolean:=false;
 v_is_followed_by boolean:=false;
 v_is_blocking boolean:=false;
 v_is_blocked_by boolean:=false;
 v_is_vip boolean:=false;
 v_trial_expires timestamptz;
 v_trial_active boolean:=false;
 v_allowed boolean;
 v_is_owner boolean:=false;
 v_platform_role text;
 v_friend_count bigint:=0;
 v_follower_count bigint:=0;
 v_following_count bigint:=0;
begin
 if v_viewer is null then raise exception 'Sign in required'; end if;
 select * into v_member from public.profiles
 where lower(username)=lower(trim(p_username)) limit 1;
 if not found then return null; end if;
 if v_member.id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid
    and not coalesce(app_private.yarnhub_is_platform_owner(),false) then
   return jsonb_build_object('private_account',true,'message','Private Account — This account is reserved for YarnHub Owner use.');
 end if;
 v_is_owner:=v_viewer=v_member.id;
 select role into v_platform_role from app_private.yarnhub_platform_roles where user_id=v_member.id;
 select * into v_details from public.member_profile_details where user_id=v_member.id;
 select field_visibility into v_settings from public.member_profile_privacy where user_id=v_member.id;
 if v_settings is null then
  v_settings:='{"real_name":"private","city":"private","mood":"public","motto":"public","signature":"public","likes_text":"public","dislikes_text":"public","good_habits":"private","bad_habits":"private","music":"public","sport":"public","profession":"members","about_me":"public"}'::jsonb;
 end if;
 if v_viewer<>v_member.id then
  v_is_friend:=app_private.yarnhub_are_friends(v_viewer,v_member.id) and not exists(select 1 from public.user_blocks b where (b.blocker_id=v_viewer and b.blocked_id=v_member.id) or (b.blocker_id=v_member.id and b.blocked_id=v_viewer));
  select exists(select 1 from public.member_follows f
    where f.follower_id=v_viewer and f.followed_id=v_member.id)
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=v_viewer and b.blocked_id=v_member.id)
         or (b.blocker_id=v_member.id and b.blocked_id=v_viewer))
    into v_is_following;
  select exists(select 1 from public.member_follows f
    where f.follower_id=v_member.id and f.followed_id=v_viewer)
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=v_viewer and b.blocked_id=v_member.id)
         or (b.blocker_id=v_member.id and b.blocked_id=v_viewer))
    into v_is_followed_by;
  select exists(select 1 from public.user_blocks b where b.blocker_id=v_viewer and b.blocked_id=v_member.id) into v_is_blocking;
  select exists(select 1 from public.user_blocks b where b.blocker_id=v_member.id and b.blocked_id=v_viewer) into v_is_blocked_by;
 end if;
 select exists(select 1 from app_private.yarnhub_vip_memberships vm
   where vm.user_id=v_member.id and (vm.expires_at is null or vm.expires_at>now())) into v_is_vip;
 select u.created_at+interval '10 minutes' into v_trial_expires from auth.users u where u.id=v_member.id;
 v_trial_active:=v_trial_expires is not null and now()<v_trial_expires;
 for v_key in select unnest(array['real_name','city','mood','motto','signature','likes_text','dislikes_text','good_habits','bad_habits','music','sport','profession','about_me']) loop
  v_visibility:=coalesce(v_settings->>v_key,case when v_key='signature' then 'public' else 'private' end);
  v_allowed:=case when v_is_owner then true when v_is_blocking or v_is_blocked_by then false when v_visibility='public' then true when v_visibility='members' then true when v_visibility='friends' then (v_is_vip or v_trial_active) and v_is_friend else false end;
  if v_allowed then v_result_details:=v_result_details||jsonb_build_object(v_key,to_jsonb(v_details)->v_key); end if;
 end loop;
 select count(*) into v_friend_count from public.friend_requests fr
 where fr.status='accepted' and
  ((fr.requester_id=v_member.id and fr.recipient_id<>v_member.id) or (fr.recipient_id=v_member.id and fr.requester_id<>v_member.id))
  and not exists(select 1 from public.user_blocks b where
   (b.blocker_id=v_member.id and b.blocked_id=case when fr.requester_id=v_member.id then fr.recipient_id else fr.requester_id end)
   or (b.blocker_id=case when fr.requester_id=v_member.id then fr.recipient_id else fr.requester_id end and b.blocked_id=v_member.id));
 select count(*) into v_follower_count from public.member_follows f
 where f.followed_id=v_member.id and not exists(select 1 from public.user_blocks b
  where (b.blocker_id=f.follower_id and b.blocked_id=f.followed_id)
     or (b.blocker_id=f.followed_id and b.blocked_id=f.follower_id));
 select count(*) into v_following_count from public.member_follows f
 where f.follower_id=v_member.id and not exists(select 1 from public.user_blocks b
  where (b.blocker_id=f.follower_id and b.blocked_id=f.followed_id)
     or (b.blocker_id=f.followed_id and b.blocked_id=f.follower_id));
 return jsonb_build_object(
  'profile',jsonb_build_object('id',v_member.id,'member_number',v_member.member_number,'username',v_member.username,'display_name',v_member.username,'country',v_member.country,'bio',v_member.bio,'avatar_url',v_member.avatar_url,'created_at',v_member.created_at,'platform_role',v_platform_role),
  'details',v_result_details,'is_owner',v_is_owner,'is_friend',v_is_friend,
  'is_following',v_is_following,'is_followed_by',v_is_followed_by,
  'is_blocking',v_is_blocking,'is_blocked_by',v_is_blocked_by,
  'friend_count',v_friend_count,'follower_count',v_follower_count,'following_count',v_following_count,
  'is_vip',v_is_vip,'trial_active',v_trial_active,'trial_expires_at',v_trial_expires,
  'can_manage_vip_privacy',(v_is_vip or v_trial_active),
  'privacy_settings',case when v_is_owner then v_settings else null end
 );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_public_cards(p_user_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 if coalesce(array_length(p_user_ids,1),0)=0 then return '[]'::jsonb; end if;
 if array_length(p_user_ids,1)>200 then raise exception 'A maximum of 200 member cards can be requested at once.'; end if;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',p.id,'username',p.username,'display_name',p.username,'country',p.country,'avatar_url',p.avatar_url,
  'rank_level',coalesce(rp.current_rank,1),'rank_name',coalesce(rd.rank_name,'Newbie'),
  'rank_badge_bucket',rb.storage_bucket,'rank_badge_path',rb.storage_path,
  'is_immortal',exists(select 1 from public.yarnhub_special_status_awards sa
    where sa.user_id=p.id and sa.status_name='Immortal' and sa.is_active),
  'immortal_badge_bucket',ib.storage_bucket,'immortal_badge_path',ib.storage_path
 ) order by array_position(p_user_ids,p.id)),'[]'::jsonb)
 into v_result
 from public.profiles p
 left join public.yarnhub_member_rank_progress rp on rp.user_id=p.id
 left join public.yarnhub_rank_definitions rd on rd.level=coalesce(rp.current_rank,1)
 left join public.yarnhub_status_badge_assets rb on rb.level=coalesce(rp.current_rank,1)
 left join public.yarnhub_special_status_badge_assets ib on ib.status_name='Immortal'
 where p.id=any(p_user_ids)
   and p.id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid;
 return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_rank_summary(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_member_id uuid;
 v_progress public.yarnhub_member_rank_progress%rowtype;
 v_viewer_id uuid := (select auth.uid());
begin
 if v_viewer_id is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id
 from public.profiles p
 where lower(p.username)=lower(trim(coalesce(p_username,'')))
 limit 1;
 if v_member_id is null then return null; end if;
 select * into v_progress
 from public.yarnhub_member_rank_progress rp
 where rp.user_id=v_member_id;
 if not found then
  return jsonb_build_object(
   'active_seconds',case when v_viewer_id=v_member_id then 0 else null end,
   'lifetime_points',0,'seasonal_points',0,'forum_contributions',0,'current_rank',1
  );
 end if;
 return jsonb_build_object(
  'active_seconds',case when v_viewer_id=v_member_id then v_progress.active_seconds else null end,
  'lifetime_points',v_progress.lifetime_points,
  'seasonal_points',v_progress.seasonal_points,
  'forum_contributions',v_progress.forum_contributions,
  'current_rank',v_progress.current_rank
 );
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_status(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid();
 v_member_id uuid;
 v_level smallint:=1;
 v_rank_name text:='Newbie';
 v_rank_bucket text;
 v_rank_path text;
 v_immortal boolean:=false;
 v_immortal_bucket text;
 v_immortal_path text;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p
 where lower(p.username)=lower(trim(coalesce(p_username,''))) limit 1;
 if v_member_id is null then return null; end if;
 if exists(select 1 from public.user_blocks b where
   (b.blocker_id=v_uid and b.blocked_id=v_member_id)
   or (b.blocker_id=v_member_id and b.blocked_id=v_uid)) then return null; end if;
 select coalesce(rp.current_rank,1) into v_level
 from public.yarnhub_member_rank_progress rp where rp.user_id=v_member_id;
 select rd.rank_name into v_rank_name from public.yarnhub_rank_definitions rd where rd.level=v_level;
 select b.storage_bucket,b.storage_path into v_rank_bucket,v_rank_path
 from public.yarnhub_status_badge_assets b where b.level=v_level;
 select exists(select 1 from public.yarnhub_special_status_awards a
   where a.user_id=v_member_id and a.status_name='Immortal' and a.is_active)
 into v_immortal;
 if v_immortal then
   select b.storage_bucket,b.storage_path into v_immortal_bucket,v_immortal_path
   from public.yarnhub_special_status_badge_assets b where b.status_name='Immortal';
 end if;
 return jsonb_build_object(
  'rank_level',coalesce(v_level,1),'rank_name',coalesce(v_rank_name,'Newbie'),
  'rank_badge_bucket',v_rank_bucket,'rank_badge_path',v_rank_path,
  'is_immortal',v_immortal,'immortal_badge_bucket',v_immortal_bucket,'immortal_badge_path',v_immortal_path
 );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_vip_badge(p_username text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ declare uid uuid:=auth.uid(); member_id uuid; begin if uid is null then raise exception 'Please sign in.'; end if; select id into member_id from public.profiles where lower(username)=lower(trim(p_username)) limit 1; if member_id is null then return false; end if; return exists(select 1 from app_private.yarnhub_vip_memberships m where m.user_id=member_id and (m.expires_at is null or m.expires_at>now())); end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_my_animal_farm()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_farm public.yarnhub_farms%rowtype;
begin
 if v_uid is null then raise exception 'Sign in to visit Animal Farm.'; end if;
 select * into v_farm from public.yarnhub_farms where user_id=v_uid;
 return jsonb_build_object(
  'farm',case when v_farm.id is null then null else jsonb_build_object('level',v_farm.level,'available_fp',v_farm.available_fp,'farm_name',v_farm.farm_name) end,
  'catalog',(select coalesce(jsonb_agg(jsonb_build_object('animal_key',c.animal_key,'animal_name',c.animal_name,'product_name',c.product_name,'unlock_level',c.unlock_level,'price_fp',c.price_fp,'product_gold_coins',c.product_gold_coins,'icon',c.icon) order by c.sort_order),'[]'::jsonb) from public.yarnhub_animal_catalog c where c.active),
  'animal',(select to_jsonb(a)||jsonb_build_object('animal_name',c.animal_name,'product_name',c.product_name,'icon',c.icon,'product_gold_coins',c.product_gold_coins) from public.yarnhub_farm_animals a join public.yarnhub_animal_catalog c using(animal_key) where a.user_id=v_uid),
  'inventory',(select coalesce(jsonb_agg(jsonb_build_object('animal_key',i.animal_key,'animal_name',c.animal_name,'product_name',c.product_name,'quantity',i.product_quantity,'gold_coins_each',c.product_gold_coins) order by c.sort_order),'[]'::jsonb) from public.yarnhub_animal_inventory i join public.yarnhub_animal_catalog c using(animal_key) where i.user_id=v_uid)
 );
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_my_chat_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce((select role from app_private.yarnhub_platform_roles where user_id=auth.uid()),
   (select role from app_private.forum_staff_roles where user_id=auth.uid() order by case role when 'admin' then 1 else 2 end limit 1),'member')
 where auth.uid() is not null;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_my_profile_interactions()
 RETURNS TABLE(interaction_type text, direction text, member_id uuid, username text, display_name text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with me as (select auth.uid() as id),
  events as (
    select 'Love'::text as interaction_type, 'Received'::text as direction,
           l.actor_id as member_id, l.created_at
    from public.profile_love_events l, me where l.profile_user_id = me.id
    union all
    select 'Love'::text, 'Sent'::text, l.profile_user_id, l.created_at
    from public.profile_love_events l, me where l.actor_id = me.id
    union all
    select 'Like'::text, 'Received'::text, l.actor_id, l.created_at
    from public.profile_likes l, me where l.profile_user_id = me.id
    union all
    select 'Like'::text, 'Sent'::text, l.profile_user_id, l.created_at
    from public.profile_likes l, me where l.actor_id = me.id
  )
  select e.interaction_type, e.direction, e.member_id,
         p.username, p.display_name, e.created_at
  from events e join public.profiles p on p.id = e.member_id
  where (select id from me) is not null
  order by e.created_at desc
  limit 500;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_my_vip_status()
 RETURNS TABLE(is_vip boolean, plan_code text, started_at timestamp with time zone, expires_at timestamp with time zone, auto_renew boolean, next_renewal_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := auth.uid();
begin
 if uid is null then raise exception 'Please sign in.'; end if;
 return query
 select (m.user_id is not null and (m.expires_at is null or m.expires_at>now())),
        m.plan_code,m.started_at,m.expires_at,m.auto_renew,m.next_renewal_at
 from (select uid as user_id) u
 left join app_private.yarnhub_vip_memberships m on m.user_id=u.user_id;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_my_wallet_transactions()
 RETURNS TABLE(currency text, amount bigint, transaction_type text, source text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select t.currency,t.amount,t.transaction_type,t.source,t.created_at
  from app_private.yarnhub_wallet_transactions t
  where t.user_id = auth.uid()
    and t.created_at >= now() - interval '48 hours'
  order by t.created_at desc;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_nickname_color(p_username text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_member_id uuid; v_color text;
begin
 select p.id,p.nickname_color into v_member_id,v_color
 from public.profiles p where lower(p.username)=lower(trim(p_username)) limit 1;
 if v_member_id is null then return '#f0cf83'; end if;
 if exists(select 1 from app_private.yarnhub_vip_memberships m where m.user_id=v_member_id and (m.expires_at is null or m.expires_at>now())) then
  return coalesce(v_color,'#f0cf83');
 end if;
 return '#f0cf83';
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_nickname_colors(p_user_ids uuid[])
 RETURNS TABLE(user_id uuid, nickname_color text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p.id,coalesce(p.nickname_color,'#f0cf83')
 from public.profiles p
 where p.id=any(coalesce(p_user_ids,'{}'::uuid[]))
 and exists(
  select 1 from app_private.yarnhub_vip_memberships m
  where m.user_id=p.id and (m.expires_at is null or m.expires_at>now())
 );
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_plot_growth(p_plot_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid := auth.uid();
 v_plot public.yarnhub_farm_plots%rowtype;
 v_first_crop_free boolean := false;
 v_now timestamptz := pg_catalog.clock_timestamp();
 v_gain numeric(5,2);
 v_live_gain numeric(7,4) := 0;
 v_actions jsonb;
 v_wait interval;
 v_expected_ready timestamptz;
begin
 if v_user is null then raise exception 'Please sign in to manage your farm.'; end if;

 select p.* into v_plot
 from public.yarnhub_farm_plots p
 join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id=v_user
 for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;

 select not f.first_crop_sale_used into v_first_crop_free
 from public.yarnhub_farms f
 where f.id=v_plot.farm_id and f.user_id=v_user;

 select coalesce(sum(case action_type when 'water' then 10 when 'fertilizer' then 10 when 'boost' then 20 else 0 end),0)
 into v_gain
 from public.yarnhub_farm_plot_actions
 where plot_id=p_plot_id and started_at>=v_plot.planted_at and completed_at is null and completes_at<=v_now;

 if v_gain>0 then
  update public.yarnhub_farm_plot_actions
  set completed_at=v_now
  where plot_id=p_plot_id and started_at>=v_plot.planted_at and completed_at is null and completes_at<=v_now;

  update public.yarnhub_farm_plots
  set growth_progress=least(100,growth_progress+v_gain),
      growth_completed_at=case when least(100,growth_progress+v_gain)>=100 then coalesce(growth_completed_at,v_now) else growth_completed_at end,
      plot_status=case when least(100,growth_progress+v_gain)>=100 then 'mature' else plot_status end
  where id=p_plot_id returning * into v_plot;
 end if;

 select coalesce(sum(10::numeric*greatest(0,least(1,
   extract(epoch from(v_now-a.started_at))/nullif(extract(epoch from(a.completes_at-a.started_at)),0)
 ))),0)
 into v_live_gain
 from public.yarnhub_farm_plot_actions a
 where a.plot_id=p_plot_id and a.started_at>=v_plot.planted_at and a.action_type='water' and a.completed_at is null and a.completes_at>v_now;

 if v_plot.growth_progress>=100 then
  if v_first_crop_free then
   -- The first crop is sold directly at maturity; it has no post-growth wait.
   v_plot.harvest_ready_at := v_now;
  else
   v_wait:=case v_plot.crop_key
    when 'chili' then interval '3 hours' when 'beet' then interval '4 hours'
    when 'pumpkin' then interval '5 hours' when 'pineapple' then interval '8 hours'
    when 'apple' then interval '10 hours' when 'orange' then interval '12 hours'
    when 'grapes' then interval '15 hours' when 'strawberry' then interval '18 hours'
    when 'watermelon' then interval '24 hours' else null end;
   if v_wait is not null then
    v_expected_ready:=coalesce(v_plot.growth_completed_at,v_now)+v_wait*((100-v_plot.telegram_reduction_percent)::numeric/100)::double precision;
    if v_plot.harvest_ready_at is null or v_expected_ready<v_plot.harvest_ready_at then
     update public.yarnhub_farm_plots set harvest_ready_at=v_expected_ready
     where id=p_plot_id returning * into v_plot;
    end if;
   end if;
  end if;
 end if;

 select coalesce(jsonb_agg(jsonb_build_object(
   'action_type',a.action_type,'started_at',a.started_at,'completes_at',a.completes_at,
   'seconds_left',greatest(0,ceil(extract(epoch from(a.completes_at-v_now)))::integer)
 ) order by a.action_type),'[]'::jsonb)
 into v_actions
 from public.yarnhub_farm_plot_actions a
 where a.plot_id=p_plot_id and a.started_at>=v_plot.planted_at and a.completed_at is null;

 return jsonb_build_object(
  'plot_id',v_plot.id,'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,'plot_status',v_plot.plot_status,
  'growth_progress',case when v_plot.growth_progress>=100 then 100 else least(99.99,v_plot.growth_progress+v_live_gain) end,
  'growth_completed_at',v_plot.growth_completed_at,'harvest_ready_at',v_plot.harvest_ready_at,
  'harvest_seconds_left',case when v_first_crop_free and v_plot.growth_progress>=100 then 0
    when v_plot.harvest_ready_at is null then null
    else greatest(0,ceil(extract(epoch from(v_plot.harvest_ready_at-v_now)))::integer) end,
  'first_crop_free',v_first_crop_free,
  'harvested_at',v_plot.harvested_at,'actions',v_actions
 );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_premium_profile_locks(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_member_id uuid; v_is_vip boolean:=false; v_latest boolean:=false; v_guestbook boolean:=false;
begin
 select p.id,p.premium_lock_latest_actions,p.premium_lock_guestbook
 into v_member_id,v_latest,v_guestbook
 from public.profiles p where lower(p.username)=lower(trim(p_username)) limit 1;
 if v_member_id is null then return jsonb_build_object('lock_latest_actions',false,'lock_guestbook',false); end if;
 select exists(select 1 from app_private.yarnhub_vip_memberships m where m.user_id=v_member_id and (m.expires_at is null or m.expires_at>now())) into v_is_vip;
 if not v_is_vip then return jsonb_build_object('lock_latest_actions',false,'lock_guestbook',false); end if;
 return jsonb_build_object('lock_latest_actions',coalesce(v_latest,false),'lock_guestbook',coalesce(v_guestbook,false));
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_profile_interaction_counts(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_profile_id uuid;
  v_likes bigint := 0;
  v_love bigint := 0;
  v_viewer_love_last_at timestamptz;
  v_viewer_liked boolean := false;
begin
  if v_uid is null then raise exception 'Sign in required'; end if;

  select p.id into v_profile_id
  from public.profiles p
  where lower(p.username) = lower(trim(coalesce(p_username, '')))
  limit 1;

  if v_profile_id is null then
    return jsonb_build_object('likes',0,'love',0,'viewer_liked',false,'viewer_love_last_at',null);
  end if;

  if exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = v_uid and b.blocked_id = v_profile_id)
       or (b.blocker_id = v_profile_id and b.blocked_id = v_uid)
  ) then
    return jsonb_build_object('likes',0,'love',0,'viewer_liked',false,'viewer_love_last_at',null);
  end if;

  select count(*) into v_likes
  from public.profile_likes l where l.profile_user_id = v_profile_id;

  select count(*) into v_love
  from public.profile_love_events e where e.profile_user_id = v_profile_id;

  select exists (
    select 1 from public.profile_likes l
    where l.profile_user_id = v_profile_id and l.actor_id = v_uid
  ) into v_viewer_liked;

  -- Return the sender's most recent Love to ANY profile, not just this profile.
  select max(e.created_at) into v_viewer_love_last_at
  from public.profile_love_events e
  where e.actor_id = v_uid;

  return jsonb_build_object(
    'likes', v_likes,
    'love', v_love,
    'viewer_liked', v_viewer_liked,
    'viewer_love_last_at', v_viewer_love_last_at
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_profile_view_count(p_username text)
 RETURNS bigint
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid();
 v_profile_id uuid;
 v_count bigint;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_profile_id from public.profiles p
 where lower(p.username)=lower(trim(coalesce(p_username,''))) limit 1;
 if v_profile_id is null then return 0; end if;
 select count(*) into v_count from public.member_profile_views v where v.profile_user_id=v_profile_id;
 return coalesce(v_count,0);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_profile_wallet_presence(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid();
 v_member_id uuid;
 v_yc bigint:=0;
 v_last_seen timestamptz;
 v_activity text;
 v_activity_updated timestamptz;
 v_online boolean;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p where lower(p.username)=lower(trim(p_username)) limit 1;
 if v_member_id is null then return null; end if;
 if v_member_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and not coalesce(app_private.yarnhub_is_platform_owner(),false) then
  return jsonb_build_object('private_account',true,'message','Private Account — This account is reserved for YarnHub Owner use.');
 end if;
 select coalesce(w.balance,0)::bigint into v_yc from (select 1) seed left join app_private.yarnhub_bonus_wallets w on w.user_id=v_member_id;
 select rp.last_heartbeat_at into v_last_seen from public.yarnhub_member_rank_progress rp where rp.user_id=v_member_id;
 select a.activity_label,a.updated_at into v_activity,v_activity_updated from public.yarnhub_member_activity a where a.user_id=v_member_id;
 v_online:=coalesce(v_last_seen>=clock_timestamp()-interval '5 minutes',false);
 return jsonb_build_object(
  'yarnhub_coins',v_yc,'credits',v_yc,'last_seen_at',v_last_seen,
  'is_online',v_online,
  'activity_label',case when v_online and v_activity_updated>=clock_timestamp()-interval '5 minutes' then v_activity else null end
 );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_get_robbery_targets()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid());
begin
 if v_uid is null then raise exception 'Sign in to visit Farm Robbery.'; end if;
 return jsonb_build_object(
  'targets',coalesce((
   select jsonb_agg(jsonb_build_object('plot_id',x.plot_id,'farm_name',x.farm_name,'owner_name',x.owner_name,'username',x.username,'crop_key',x.crop_key,'reward_fp',x.reward_fp,'harvest_ready_at',x.harvest_ready_at) order by x.harvest_ready_at)
   from (
    select p.id as plot_id,f.farm_name,coalesce(nullif(pr.display_name,''),pr.username) as owner_name,pr.username,p.crop_key,
     case p.crop_key when 'chili' then 10000 when 'beet' then 1000 when 'pumpkin' then 1500 when 'pineapple' then 2000 when 'apple' then 4000 when 'orange' then 8000 when 'grapes' then 15000 when 'strawberry' then 30000 when 'watermelon' then 40000 else 0 end as reward_fp,
     coalesce(p.harvest_ready_at,p.growth_completed_at+
      (case p.crop_key when 'chili' then interval '1 hour' when 'beet' then interval '2 hours' when 'pumpkin' then interval '3 hours' when 'pineapple' then interval '4 hours' when 'apple' then interval '5 hours' when 'orange' then interval '6 hours' when 'grapes' then interval '8 hours' when 'strawberry' then interval '10 hours' when 'watermelon' then interval '12 hours' else interval '100 years' end)*
      ((100-p.telegram_reduction_percent)::numeric/100)::double precision) as harvest_ready_at
    from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id join public.profiles pr on pr.id=f.user_id
    where f.user_id<>v_uid and exists (select 1 from public.yarnhub_member_rank_progress rp where rp.user_id=f.user_id and rp.last_heartbeat_at is not null and rp.last_heartbeat_at <= clock_timestamp()-interval '5 hours 30 minutes') and p.crop_key is not null and p.planted_at is not null and p.growth_progress>=100 and p.growth_completed_at is not null
     and coalesce(p.harvest_ready_at,p.growth_completed_at+
      (case p.crop_key when 'chili' then interval '1 hour' when 'beet' then interval '2 hours' when 'pumpkin' then interval '3 hours' when 'pineapple' then interval '4 hours' when 'apple' then interval '5 hours' when 'orange' then interval '6 hours' when 'grapes' then interval '8 hours' when 'strawberry' then interval '10 hours' when 'watermelon' then interval '12 hours' else interval '100 years' end)*
      ((100-p.telegram_reduction_percent)::numeric/100)::double precision)<=clock_timestamp()
     and not exists(select 1 from app_private.yarnhub_farm_harvest_sales s where s.plot_id=p.id and s.crop_planted_at=p.planted_at)
     and not exists(select 1 from app_private.yarnhub_farm_robberies r where r.plot_id=p.id and r.crop_planted_at=p.planted_at)
   ) x
  ),'[]'::jsonb),
  'next_robbery_at',(select max(stolen_at)+interval '24 hours' from app_private.yarnhub_farm_robberies where robber_user_id=v_uid),
  'history',coalesce((
   select jsonb_agg(jsonb_build_object('id',z.id,'direction',z.direction,'other_member',z.other_member,'farm_name',z.farm_name,'crop_key',z.crop_key,'reward_fp',z.reward_fp,'stolen_at',z.stolen_at) order by z.stolen_at desc)
   from (
    select r.id,case when r.robber_user_id=v_uid then 'outgoing' else 'incoming' end as direction,
     coalesce(nullif(pr.display_name,''),pr.username) as other_member,f.farm_name,r.crop_key,r.farm_points_stolen as reward_fp,r.stolen_at
    from app_private.yarnhub_farm_robberies r
    join public.yarnhub_farms f on f.id=r.farm_id
    join public.profiles pr on pr.id=case when r.robber_user_id=v_uid then r.victim_user_id else r.robber_user_id end
    where r.robber_user_id=v_uid or r.victim_user_id=v_uid order by r.stolen_at desc limit 20
   ) z
  ),'[]'::jsonb)
 );
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_gift_vip(p_recipient_username text, p_plan_code text)
 RETURNS TABLE(ok boolean, message text, balance bigint, recipient_username text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 uid uuid := auth.uid();
 recipient uuid;
 recipient_name text;
 price bigint;
 days_count integer;
 w bigint;
 current_m app_private.yarnhub_vip_memberships%rowtype;
 expiry timestamptz;
 tx_key text;
begin
 if uid is null then raise exception 'Please sign in.'; end if;
 if p_plan_code not in ('month_1','month_3','month_6','year_1','lifetime') then
   raise exception 'Invalid VIP gift plan.';
 end if;
 select id,username into recipient,recipient_name
 from public.profiles
 where lower(username)=lower(trim(p_recipient_username))
 limit 1;
 if recipient is null then
   return query select false,'We could not find that YarnHub UserID.',0::bigint,null::text;
   return;
 end if;
 if recipient=uid then raise exception 'You cannot gift VIP to yourself.'; end if;

 price:=case p_plan_code when 'month_1' then 100 when 'month_3' then 250
   when 'month_6' then 500 when 'year_1' then 800 when 'lifetime' then 2000 end;
 days_count:=case p_plan_code when 'month_1' then 30 when 'month_3' then 90
   when 'month_6' then 180 when 'year_1' then 365 else null end;

 insert into app_private.yarnhub_gold_wallets(user_id,balance)
 values(uid,0) on conflict(user_id) do nothing;
 select gw.balance into w
 from app_private.yarnhub_gold_wallets gw
 where gw.user_id=uid for update;

 -- Serialize gifts to a recipient, including the first gift before a membership row exists.
 perform pg_advisory_xact_lock(hashtextextended(recipient::text, 0));
 select * into current_m
 from app_private.yarnhub_vip_memberships
 where user_id=recipient for update;

 if current_m.user_id is not null
    and current_m.plan_code='lifetime'
    and (current_m.expires_at is null or current_m.expires_at>now()) then
   return query select false,'That member already has Lifetime VIP.',w,recipient_name;
   return;
 end if;
 if w<price then
   return query select false,'You do not have enough Gold Coins.',w,recipient_name;
   return;
 end if;

 if p_plan_code='lifetime' then
   expiry:=null;
 else
   expiry:=greatest(now(),coalesce(current_m.expires_at,now()))+make_interval(days=>days_count);
 end if;

 update app_private.yarnhub_gold_wallets gw
 set balance=gw.balance-price,updated_at=now()
 where gw.user_id=uid returning gw.balance into w;

 tx_key:='vip-gift-'||gen_random_uuid()::text;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(uid,'gold_coins',-price,'gift','VIP membership gift',tx_key);

 insert into app_private.yarnhub_vip_memberships(user_id,plan_code,started_at,expires_at,auto_renew,next_renewal_at,updated_at)
 values(recipient,p_plan_code,now(),expiry,false,null,now())
 on conflict(user_id) do update set
   plan_code=excluded.plan_code,
   started_at=case when app_private.yarnhub_vip_memberships.expires_at is null
     then excluded.started_at else app_private.yarnhub_vip_memberships.started_at end,
   expires_at=excluded.expires_at,
   auto_renew=false,next_renewal_at=null,updated_at=now();

 insert into app_private.yarnhub_vip_events(actor_id,recipient_id,event_type,plan_code,gold_coins,details)
 values
 (uid,recipient,'gift_sent',p_plan_code,price,jsonb_build_object('recipient_username',recipient_name,'transaction_key',tx_key)),
 (uid,recipient,'gift_received',p_plan_code,0,jsonb_build_object('sender_id',uid));

 return query select true,'VIP gift sent successfully.',w,recipient_name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_give_profile_love(p_profile_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
  v_last_love timestamptz;
  v_now timestamptz := clock_timestamp();
begin
  if v_actor is null then
    raise exception 'Sign in to give Love';
  end if;
  if p_profile_user_id is null then
    raise exception 'Member not found';
  end if;
  if not exists (select 1 from public.profiles where id = p_profile_user_id) then
    raise exception 'Member not found';
  end if;
  if exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = v_actor and b.blocked_id = p_profile_user_id)
       or (b.blocker_id = p_profile_user_id and b.blocked_id = v_actor)
  ) then
    raise exception 'Profile interactions are unavailable for this member';
  end if;

  -- Lock by sender only: one Love total per member in any rolling 24-hour window.
  perform pg_advisory_xact_lock(hashtextextended(v_actor::text, 0));
  select max(e.created_at) into v_last_love
  from public.profile_love_events e
  where e.actor_id = v_actor;

  if v_last_love is not null and v_last_love > v_now - interval '24 hours' then
    return jsonb_build_object(
      'success', false,
      'next_available_at', v_last_love + interval '24 hours'
    );
  end if;

  insert into public.profile_love_events(profile_user_id, actor_id, created_at)
  values (p_profile_user_id, v_actor, v_now);

  return jsonb_build_object(
    'success', true,
    'next_available_at', v_now + interval '24 hours'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_guard_friend_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if not app_private.yarnhub_is_platform_owner()
   and (new.requester_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid
     or new.recipient_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) then
   raise exception 'Private account';
 end if;
 if tg_op='INSERT' then
   if new.requester_id<>auth.uid() or new.status<>'pending' then
     raise exception 'You can only send a friend request from your own account.';
   end if;
   if exists(select 1 from public.user_blocks b where
      (b.blocker_id=new.requester_id and b.blocked_id=new.recipient_id)
      or (b.blocker_id=new.recipient_id and b.blocked_id=new.requester_id)) then
     raise exception 'You cannot send a friend request to a member involved in a block.';
   end if;
   if exists(select 1 from public.friend_requests fr
      where fr.status in ('pending','accepted')
       and ((fr.requester_id=new.requester_id and fr.recipient_id=new.recipient_id)
         or (fr.requester_id=new.recipient_id and fr.recipient_id=new.requester_id))) then
     raise exception 'A friend request already exists or you are already friends.';
   end if;
   return new;
 end if;
 if new.requester_id<>old.requester_id or new.recipient_id<>old.recipient_id
    or new.created_at<>old.created_at then
   raise exception 'Friend request participants cannot be changed.';
 end if;
 if old.status<>'pending' then raise exception 'This friend request has already been handled.'; end if;
 if new.status in ('accepted','declined') and auth.uid()<>old.recipient_id then
   raise exception 'Only the recipient can respond to this request.';
 end if;
 if new.status='cancelled' and auth.uid()<>old.requester_id then
   raise exception 'Only the sender can cancel this request.';
 end if;
 if new.status not in ('accepted','declined','cancelled') then
   raise exception 'Invalid friend request action.';
 end if;
 new.updated_at:=now();
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_guard_message_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
begin
 if new.conversation_id is distinct from old.conversation_id
 or new.sender_id is distinct from old.sender_id
 or new.body is distinct from old.body
 or new.image_path is distinct from old.image_path
 or new.created_at is distinct from old.created_at then
   raise exception 'Message content cannot be edited through this action.';
 end if;
 if (new.read_at is distinct from old.read_at or new.delivered_at is distinct from old.delivered_at)
   and old.sender_id = auth.uid() then
   raise exception 'Only the recipient can update delivery and read status.';
 end if;
 return new;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_harvest_and_sell(p_plot_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid();
 v_plot public.yarnhub_farm_plots%rowtype;
 v_farm public.yarnhub_farms%rowtype;
 v_sale_id bigint;
 v_reward bigint;
 v_now timestamptz:=pg_catalog.clock_timestamp();
begin
 if v_user is null then raise exception 'Please sign in to harvest.'; end if;
 perform public.yarnhub_get_plot_growth(p_plot_id);
 select p.* into v_plot from public.yarnhub_farm_plots p
 join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 if v_plot.crop_key is null or v_plot.planted_at is null then raise exception 'There is no crop to harvest in this plot.'; end if;
 if v_plot.growth_progress<100 or v_plot.growth_completed_at is null then raise exception 'Your crop must reach 100%% growth before harvesting.'; end if;
 if v_plot.harvest_ready_at is null or v_plot.harvest_ready_at>v_now then raise exception 'Your crop is still in its harvest waiting period.'; end if;
 v_reward:=case v_plot.crop_key when 'chili' then 10000 when 'beet' then 1000 when 'pumpkin' then 1500 when 'pineapple' then 2000
  when 'apple' then 4000 when 'orange' then 8000 when 'grapes' then 15000 when 'strawberry' then 30000
  when 'watermelon' then 40000 else null end;
 if v_reward is null then raise exception 'Farm Point reward for this crop has not been configured yet.'; end if;
 select * into v_farm from public.yarnhub_farms f where f.id=v_plot.farm_id and f.user_id=v_user for update;
 if not found then raise exception 'Your farm could not be found.'; end if;
 insert into app_private.yarnhub_farm_harvest_sales(user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_awarded,member_day_points_awarded,sold_at)
 values(v_user,v_farm.id,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_reward,5,v_now)
 on conflict(plot_id,crop_planted_at) do nothing returning id into v_sale_id;
 if v_sale_id is null then raise exception 'This crop has already been sold.'; end if;
 update public.yarnhub_farms set level=level+1,available_fp=available_fp+v_reward,lifetime_fp=lifetime_fp+v_reward,updated_at=v_now where id=v_farm.id;
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,farm_sale_points)
 values((v_now at time zone 'Africa/Lagos')::date,v_user,5)
 on conflict(competition_date,user_id) do update
 set farm_sale_points=app_private.yarnhub_member_day_points.farm_sale_points+5,updated_at=v_now;
 update public.yarnhub_farm_plots set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,
  growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,telegram_reduction_percent=0 where id=v_plot.id;
 return jsonb_build_object('success',true,'sale_id',v_sale_id,'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,
  'farm_points_awarded',v_reward,'member_day_points_awarded',5,'available_fp',v_farm.available_fp+v_reward,
  'lifetime_fp',v_farm.lifetime_fp+v_reward,'level',v_farm.level+1,'sold_at',v_now);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_harvest_crop(p_plot_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_plot public.yarnhub_farm_plots%rowtype;
  v_farm public.yarnhub_farms%rowtype;
  v_reward bigint;
  v_inventory_id uuid;
  v_sale_id bigint;
  v_now timestamptz := pg_catalog.clock_timestamp();
  v_sell_at timestamptz;
begin
  if v_user is null then raise exception 'Please sign in to harvest.'; end if;
  perform public.yarnhub_get_plot_growth(p_plot_id);

  select p.* into v_plot
  from public.yarnhub_farm_plots p
  join public.yarnhub_farms f on f.id=p.farm_id
  where p.id=p_plot_id and f.user_id=v_user
  for update of p;
  if not found then raise exception 'Farm plot not found or access denied.'; end if;
  if v_plot.crop_key is null or v_plot.planted_at is null then raise exception 'There is no crop to harvest in this field.'; end if;
  if v_plot.growth_progress < 100 or v_plot.growth_completed_at is null then raise exception 'Your crop must reach 100%% growth before harvesting.'; end if;

  select f.* into v_farm
  from public.yarnhub_farms f
  where f.id=v_plot.farm_id and f.user_id=v_user
  for update;
  if not found then raise exception 'Your farm could not be found.'; end if;

  select c.harvest_reward_fp into v_reward
  from public.yarnhub_farm_crop_catalog c
  where c.crop_key=v_plot.crop_key and c.active=true;
  if v_reward is null or v_reward <= 0 then raise exception 'Farm Point reward for this crop is not configured.'; end if;

  if not v_farm.first_crop_sale_used then
    insert into app_private.yarnhub_farm_harvest_sales
      (user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_awarded,member_day_points_awarded,sold_at)
    values (v_user,v_farm.id,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_reward,5,v_now)
    on conflict(plot_id,crop_planted_at) do nothing
    returning id into v_sale_id;
    if v_sale_id is null then raise exception 'This crop has already been sold.'; end if;

    update public.yarnhub_farms
    set first_crop_sale_used=true,
        level=level+1,
        available_fp=available_fp+v_reward,
        updated_at=v_now
    where id=v_farm.id;

    insert into app_private.yarnhub_member_day_points(competition_date,user_id,farm_sale_points)
    values((v_now at time zone 'Africa/Lagos')::date,v_user,5)
    on conflict(competition_date,user_id) do update
    set farm_sale_points=app_private.yarnhub_member_day_points.farm_sale_points+5,
        updated_at=v_now;

    update public.yarnhub_farm_plots
    set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,
        growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,
        telegram_reduction_percent=0
    where id=v_plot.id;

    return pg_catalog.jsonb_build_object(
      'success',true,'sold_immediately',true,'sale_id',v_sale_id,
      'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,
      'farm_points_awarded',v_reward,'member_day_points_awarded',5,
      'available_fp',v_farm.available_fp+v_reward,'level',v_farm.level+1,'sold_at',v_now,
      'message','Your free first crop was sold immediately at 100% growth.'
    );
  end if;

  if v_plot.harvest_ready_at is null or v_plot.harvest_ready_at > v_now then
    raise exception 'Your crop is still in its harvest waiting period.';
  end if;

  v_sell_at := v_now;
  insert into app_private.yarnhub_farm_harvest_inventory
    (farm_id,user_id,source_plot_id,crop_key,crop_planted_at,harvested_at,sell_available_at,reward_fp)
  values (v_farm.id,v_user,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_now,v_sell_at,v_reward)
  on conflict (source_plot_id,crop_planted_at) do nothing
  returning id into v_inventory_id;
  if v_inventory_id is null then raise exception 'This crop has already been harvested.'; end if;

  update public.yarnhub_farm_plots
  set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,
      growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,
      telegram_reduction_percent=0
  where id=v_plot.id;

  return pg_catalog.jsonb_build_object(
    'success',true,'sold_immediately',false,'inventory_id',v_inventory_id,
    'crop_key',v_plot.crop_key,'plot_number',v_plot.plot_number,
    'farm_points_to_award',v_reward,'harvested_at',v_now,'sell_available_at',v_sell_at,
    'message','Harvest stored. Your field is free to plant again, and your harvested crop is ready to sell.'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_is_platform_owner()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select auth.uid() is not null and exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id = auth.uid() and r.role = 'owner'
  );
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_is_profile_cosmetics_admin()
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return false;
  end if;
  return app_private.yarnhub_is_profile_admin();
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_is_support_staff()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select auth.uid() is not null and exists (
   select 1 from app_private.yarnhub_platform_roles r
   where r.user_id = auth.uid() and r.role in ('owner','admin','moderator')
 );
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_jackmate_join(p_bet integer, p_system_enabled boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  uid uuid := auth.uid();
  r app_private.yarnhub_game_rounds%rowtype;
  new_balance integer;
  already boolean;
  opening_card integer;
begin
  if uid is null then raise exception 'Sign in required'; end if;
  if uid = (select id from public.profiles where username = 'system_1') then
    raise exception 'The YarnHub System account cannot start a player session';
  end if;
  if p_bet is null or p_bet < 200 or p_bet > 50000 then
    raise exception 'Choose a card price between 200 and 50,000 Credits';
  end if;

  perform pg_advisory_xact_lock(hashtext('yarnhub-jackmate-room'));

  select * into r
  from app_private.yarnhub_game_rounds
  where game_code = 'jack-n-mate' and status = 'open'
  order by started_at desc
  limit 1
  for update;

  if found and now() >= r.ends_at then
    perform app_private.yarnhub_jackmate_settle(r.id);
    r := null;
  end if;

  if r.id is null then
    insert into app_private.yarnhub_game_rounds
      (game_code, bet, started_by, started_at, ends_at, system_enabled)
    values
      ('jack-n-mate', p_bet, uid, now(), now() + interval '60 seconds', coalesce(p_system_enabled,false))
    returning * into r;
  elsif r.bet <> p_bet then
    raise exception 'This game costs % Credits per card. Join using that amount.', r.bet;
  elsif coalesce(p_system_enabled,false) then
    raise exception 'YarnHub System setting can only be chosen when starting a new game';
  end if;

  select exists(
    select 1 from app_private.yarnhub_game_players
    where round_id = r.id and user_id = uid
  ) into already;

  if already then raise exception 'You have already joined this game'; end if;

  insert into app_private.yarnhub_bonus_wallets(user_id, balance, next_available_at)
  values(uid, 0, now() + interval '30 minutes')
  on conflict(user_id) do nothing;

  update app_private.yarnhub_bonus_wallets
  set balance = balance - p_bet, updated_at = now()
  where user_id = uid and balance >= p_bet
  returning balance into new_balance;

  if not found then raise exception 'Not enough Credits'; end if;

  insert into app_private.yarnhub_wallet_transactions
    (user_id, currency, amount, transaction_type, source, source_key)
  values
    (uid, 'credits', -p_bet, 'bet', 'Jack n Mate entry', r.id::text || '-bet-' || uid::text);

  opening_card := floor(random() * 100)::integer + 1;

  insert into app_private.yarnhub_game_players(round_id, user_id, bet, cards)
  values(r.id, uid, p_bet, array[opening_card]);

  if r.started_by = uid and r.system_enabled then
    perform app_private.yarnhub_jackmate_add_system_bot(r.id, p_bet);
  end if;

  return jsonb_build_object(
    'round_id', r.id,
    'bet', r.bet,
    'ends_at', r.ends_at,
    'balance', new_balance,
    'opening_card', opening_card,
    'card_count', 1,
    'system_enabled', r.system_enabled,
    'is_vip', false,
    'max_bet', 50000
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_jackmate_pick()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 uid uuid:=auth.uid();
 r app_private.yarnhub_game_rounds%rowtype;
 p app_private.yarnhub_game_players%rowtype;
 card integer;
 new_balance integer;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 select * into r from app_private.yarnhub_game_rounds
 where game_code='jack-n-mate' and status='open'
 order by started_at desc limit 1 for update;
 if not found or now()>=r.ends_at then raise exception 'This round has ended'; end if;
 select * into p from app_private.yarnhub_game_players
 where round_id=r.id and user_id=uid for update;
 if not found then raise exception 'Join the round first'; end if;
 if cardinality(p.cards)>=2 then raise exception 'You have already picked two cards'; end if;
 if p.extra_bet>0 then raise exception 'Your second card has already been paid for'; end if;

 update app_private.yarnhub_bonus_wallets
 set balance=balance-p.bet,updated_at=now()
 where user_id=uid and balance>=p.bet
 returning balance into new_balance;
 if not found then raise exception 'Not enough Credits for your second card. You need % Credits.',p.bet; end if;

 insert into app_private.yarnhub_wallet_transactions
 (user_id,currency,amount,transaction_type,source,source_key)
 values(uid,'credits',-p.bet,'bet','Jack n Mate second card',r.id::text||'-second-card-'||uid::text);

 card:=floor(random()*100)::integer+1;
 update app_private.yarnhub_game_players
 set cards=array_append(cards,card),extra_bet=p.bet
 where round_id=r.id and user_id=uid;

 return jsonb_build_object('card',card,'card_number',cardinality(p.cards)+1,'card_cost',p.bet,'balance',new_balance,'ends_at',r.ends_at);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_jackmate_settle()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); r app_private.yarnhub_game_rounds%rowtype;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 select * into r from app_private.yarnhub_game_rounds where game_code='jack-n-mate' and status='open' order by started_at desc limit 1 for update;
 if not found then return jsonb_build_object('settled',false); end if;
 if now()<r.ends_at then return jsonb_build_object('settled',false,'ends_at',r.ends_at); end if;
 perform app_private.yarnhub_jackmate_settle(r.id);
 return jsonb_build_object('settled',true,'round_id',r.id);
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_jackmate_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 uid uuid:=auth.uid();
 r app_private.yarnhub_game_rounds%rowtype;
 players jsonb;
 mine integer[];
 best integer;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 select * into r from app_private.yarnhub_game_rounds
 where game_code='jack-n-mate' order by started_at desc limit 1;
 if not found then return jsonb_build_object('round',null); end if;

 if r.status='open' and now()>=r.ends_at then
   perform app_private.yarnhub_jackmate_settle(r.id);
   select * into r from app_private.yarnhub_game_rounds x where x.id=r.id;
 end if;

 select cards into mine from app_private.yarnhub_game_players where round_id=r.id and user_id=uid;
 select max(v) into best from app_private.yarnhub_game_players p cross join lateral unnest(p.cards) v where p.round_id=r.id;
 select coalesce(jsonb_agg(jsonb_build_object(
   'username',pr.username,'display_name',case when pr.username='system_1' then 'YarnHub System' else pr.display_name end,
   'card_count',cardinality(gp.cards),
   'cards',case when r.status='settled' or gp.user_id=uid then to_jsonb(gp.cards) else '[]'::jsonb end,
   'score',case when r.status='settled' then (select max(x) from unnest(gp.cards) x) else null end,
   'is_system',pr.username='system_1',
   'is_winner',case when r.status='settled' then gp.user_id=any(r.winner_ids) else false end
 ) order by gp.joined_at),'[]'::jsonb)
 into players from app_private.yarnhub_game_players gp
 join public.profiles pr on pr.id=gp.user_id where gp.round_id=r.id;
 return jsonb_build_object(
  'round_id',r.id,'status',r.status,'bet',r.bet,'started_at',r.started_at,'ends_at',r.ends_at,
  'system_enabled',r.system_enabled,
  'player_count',(select count(*) from app_private.yarnhub_game_players where round_id=r.id),
  'pot',case when r.status='settled' then r.pot else
    (select coalesce(sum(bet+extra_bet),0) from app_private.yarnhub_game_players where round_id=r.id) end,
  'players',players,'my_cards',coalesce(to_jsonb(mine),'[]'::jsonb),
  'best_card',case when r.status='settled' then best else null end,
  'winner_ids',to_jsonb(r.winner_ids)
 );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_like_profile(p_profile_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'Sign in to Like a profile'; end if;
  if p_profile_user_id is null or p_profile_user_id = v_actor then
    raise exception 'You cannot Like your own profile';
  end if;
  if not exists (select 1 from public.profiles where id = p_profile_user_id) then
    raise exception 'Member not found';
  end if;
  if exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = v_actor and b.blocked_id = p_profile_user_id)
       or (b.blocker_id = p_profile_user_id and b.blocked_id = v_actor)
  ) then
    raise exception 'Profile interactions are unavailable for this member';
  end if;

  insert into public.profile_likes(profile_user_id, actor_id)
  values (p_profile_user_id, v_actor)
  on conflict (profile_user_id, actor_id) do nothing;

  if not found then
    return jsonb_build_object('success', false, 'already_liked', true);
  end if;
  return jsonb_build_object('success', true, 'already_liked', false);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_list_staff_members()
 RETURNS TABLE(user_id uuid, username text, display_name text, country text, avatar_url text, staff_roles text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p.id,p.username,p.display_name,p.country,p.avatar_url,
        string_agg(distinct s.staff_role,', ' order by s.staff_role) as staff_roles
 from (
   select r.user_id,r.role as staff_role from app_private.forum_staff_roles r
   union
   select r.user_id,r.role as staff_role from app_private.yarnhub_platform_roles r
 ) s
 join public.profiles p on p.id=s.user_id
 where auth.uid() is not null
   and (p.id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or app_private.yarnhub_is_platform_owner())
 group by p.id,p.username,p.display_name,p.country,p.avatar_url
 order by lower(coalesce(p.display_name,p.username))
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_list_vip_members()
 RETURNS TABLE(user_id uuid, username text, display_name text, country text, avatar_url text, plan_code text, expires_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p.id,p.username,p.display_name,p.country,p.avatar_url,m.plan_code,m.expires_at
 from app_private.yarnhub_vip_memberships m
 join public.profiles p on p.id=m.user_id
 where auth.uid() is not null
   and (m.expires_at is null or m.expires_at>now())
   and (p.id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or app_private.yarnhub_is_platform_owner())
 order by (m.expires_at is null) desc,m.expires_at desc nulls first,lower(coalesce(p.display_name,p.username))
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_moment_cleanup_expired()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare n integer;
begin
 update public.yarnhub_member_moments set status='expired'
 where status='active' and expires_at<=now();
 get diagnostics n=row_count;
 delete from app_private.yarnhub_moment_submission_log where created_at<now()-interval '30 days';
 return n;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_my_wallet()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_yc app_private.yarnhub_bonus_wallets%rowtype;
  v_gc app_private.yarnhub_gold_wallets%rowtype;
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  select * into v_yc from app_private.yarnhub_bonus_wallets where user_id=v_user;
  select * into v_gc from app_private.yarnhub_gold_wallets where user_id=v_user;
  return jsonb_build_object(
    'yarnhub_coins',coalesce(v_yc.balance,0),
    'gold_coins',coalesce(v_gc.balance,0),
    'yc_wallet_frozen',coalesce(v_yc.wallet_frozen,false),
    'yc_freeze_reason',case when coalesce(v_yc.wallet_frozen,false) then v_yc.freeze_reason else null end,
    'yc_next_claim_at',v_yc.next_available_at,
    'gc_next_claim_at',v_gc.next_available_at,
    'conversion_rate_gc_to_yc',(select gc_to_yc_rate from app_private.yarnhub_economy_settings where id=1),
    'yc_transfer_min',(select transfer_min_yc from app_private.yarnhub_economy_settings where id=1),
    'yc_transfer_max',(select transfer_max_yc from app_private.yarnhub_economy_settings where id=1),
    'yc_transfer_fee_percent',(select transfer_sender_fee_percent from app_private.yarnhub_economy_settings where id=1)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_my_wallet_history(p_limit integer DEFAULT 50, p_offset integer DEFAULT 0, p_currency text DEFAULT NULL::text)
 RETURNS TABLE(transaction_id bigint, currency text, amount bigint, transaction_type text, source text, created_at timestamp with time zone, balance_after bigint, reference_id uuid, metadata jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Sign in required'; end if;
  if p_limit is null or p_limit<1 or p_limit>100 then raise exception 'Limit must be between 1 and 100'; end if;
  if p_offset is null or p_offset<0 then raise exception 'Offset cannot be negative'; end if;
  if p_currency is not null and p_currency not in ('yarnhub_coins','credits','gold_coins') then
    raise exception 'Unsupported currency filter';
  end if;

  return query
  select t.id,
    case when t.currency='credits' then 'yarnhub_coins' else t.currency end,
    t.amount,t.transaction_type,t.source,t.created_at,t.balance_after,t.reference_id,t.metadata
  from app_private.yarnhub_wallet_transactions t
  where t.user_id=v_user
    and (p_currency is null or t.currency=p_currency or (p_currency='yarnhub_coins' and t.currency='credits'))
  order by t.created_at desc,t.id desc
  limit p_limit offset p_offset;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_notify_sender_telegram_accepted()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.status = 'accepted' and old.status is distinct from new.status then
    insert into public.yarnhub_farm_system_notifications(user_id, telegram_id, title, body)
    values (
      new.sender_user_id,
      new.id,
      'Your Telegram has been accepted!',
      'Your ' || initcap(new.crop_key) || ' Telegram was accepted. The recipient has received ' ||
      new.fp_amount::text || ' FP, and your crop waiting time has been reduced by 50%.'
    )
    on conflict (telegram_id) do nothing;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_assign_staff(p_username text, p_role text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_target uuid;
  v_old_role text;
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id = auth.uid() and r.role = 'owner'
  ) then
    raise exception 'Owner access required';
  end if;
  if p_role not in ('admin','moderator') then
    raise exception 'Only Admin or Moderator can be appointed';
  end if;
  if p_username is null or length(trim(p_username)) < 4 then
    raise exception 'Enter a valid YarnHub UserID';
  end if;
  select p.id into v_target
  from public.profiles p
  where lower(p.username) = lower(trim(p_username));
  if v_target is null then
    raise exception 'No YarnHub member found with that UserID';
  end if;
  if v_target = auth.uid() or exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id = v_target and r.role = 'owner'
  ) then
    raise exception 'The permanent Owner cannot be appointed or changed here';
  end if;
  select r.role into v_old_role
  from app_private.yarnhub_platform_roles r where r.user_id = v_target;
  insert into app_private.yarnhub_platform_roles(user_id, role, assigned_by)
  values (v_target, p_role, auth.uid())
  on conflict (user_id) do update
    set role = excluded.role, assigned_by = excluded.assigned_by, assigned_at = now();
  insert into app_private.yarnhub_platform_role_events(target_user_id,actor_user_id,action,old_role,new_role)
  values (v_target,auth.uid(),case when v_old_role is null then 'assigned' else 'changed' end,v_old_role,p_role);
  return jsonb_build_object('success',true,'username',lower(trim(p_username)),'role',p_role);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_economy_audit(p_limit integer DEFAULT 30)
 RETURNS TABLE(audit_id bigint, action text, username text, reason text, before_state jsonb, after_state jsonb, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if p_limit<1 or p_limit>100 then raise exception 'Invalid audit limit'; end if;
 return query
 select a.id,a.action,p.username,a.reason,a.before_state,a.after_state,a.created_at
 from app_private.yarnhub_economy_admin_audit a
 left join public.profiles p on p.id=a.target_user_id
 order by a.created_at desc limit p_limit;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_economy_find_members(p_query text DEFAULT ''::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS TABLE(user_id uuid, username text, display_name text, member_number bigint, yc_balance bigint, gc_balance bigint, wallet_frozen boolean, freeze_reason text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if p_limit<1 or p_limit>50 or p_offset<0 then raise exception 'Invalid member list range'; end if;
 return query
 select p.id,p.username,p.display_name,p.member_number,coalesce(y.balance,0),coalesce(g.balance,0),coalesce(y.wallet_frozen,false),y.freeze_reason
 from public.profiles p
 left join app_private.yarnhub_bonus_wallets y on y.user_id=p.id
 left join app_private.yarnhub_gold_wallets g on g.user_id=p.id
 where coalesce(trim(p_query),'')='' or p.username ilike '%'||trim(p_query)||'%' or coalesce(p.display_name,'') ilike '%'||trim(p_query)||'%'
 order by p.username
 limit p_limit offset p_offset;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_economy_leaderboard()
 RETURNS TABLE(rank_number bigint, user_id uuid, username text, display_name text, avatar_url text, yc_balance bigint, wallet_frozen boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 return query select row_number() over(order by w.balance desc,p.username asc),p.id,p.username,p.display_name,p.avatar_url,w.balance,w.wallet_frozen
 from app_private.yarnhub_bonus_wallets w join public.profiles p on p.id=w.user_id
 where w.balance>0 and p.username<>'system_1'
 order by w.balance desc,p.username asc limit 10;
end;$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_economy_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_result jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select jsonb_build_object(
  'yc_circulation',coalesce((select sum(balance) from app_private.yarnhub_bonus_wallets),0),
  'yc_wallet_count',(select count(*) from app_private.yarnhub_bonus_wallets),
  'yc_earned_total',coalesce((select sum(amount) from app_private.yarnhub_wallet_transactions where currency in ('credits','yarnhub_coins') and amount>0 and transaction_type not in ('transfer_in','conversion_in')),0),
  'yc_spent_total',coalesce((select -sum(amount) from app_private.yarnhub_wallet_transactions where currency in ('credits','yarnhub_coins') and amount<0 and transaction_type<>'transfer_out'),0),
  'yc_fees_removed',coalesce((select -sum(amount) from app_private.yarnhub_wallet_transactions where currency in ('credits','yarnhub_coins') and transaction_type='transfer_fee' and amount<0),0),
  'yc_transfer_volume',coalesce((select sum(amount) from app_private.yarnhub_member_transfers where currency in ('credits','yarnhub_coins')),0),
  'gc_circulation',coalesce((select sum(balance) from app_private.yarnhub_gold_wallets),0),
  'gc_wallet_count',(select count(*) from app_private.yarnhub_gold_wallets),
  'gc_issued_total',coalesce((select sum(amount) from app_private.yarnhub_wallet_transactions where currency='gold_coins' and amount>0),0),
  'gc_converted_out',coalesce((select -sum(amount) from app_private.yarnhub_wallet_transactions where currency='gold_coins' and amount<0 and transaction_type ilike '%convert%'),0),
  'frozen_wallets',(select count(*) from app_private.yarnhub_bonus_wallets where wallet_frozen),
  'member_count',(select count(*) from public.profiles),
  'updated_at',(select updated_at from app_private.yarnhub_economy_settings where id=1),
  'settings',(select to_jsonb(s)-'id' from app_private.yarnhub_economy_settings s where id=1)
 ) into v_result;
 return v_result;
end;$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_economy_update_settings(p_yc_claim_amount integer, p_yc_claim_interval_minutes integer, p_gc_claim_amount integer, p_gc_claim_interval_minutes integer, p_transfer_min_yc bigint, p_transfer_max_yc bigint, p_transfer_sender_fee_percent numeric, p_football_min_stake_yc bigint, p_football_max_stake_yc bigint, p_football_bookmaker_margin_percent numeric, p_football_max_accumulator_selections smallint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_actor uuid:=auth.uid(); v_before jsonb; v_after jsonb;
begin
 if v_actor is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if p_yc_claim_amount not between 1 and 1000000 or p_yc_claim_interval_minutes not between 5 and 1440
  or p_gc_claim_amount not between 1 and 10000 or p_gc_claim_interval_minutes not between 5 and 1440
  or p_transfer_min_yc<1 or p_transfer_max_yc<p_transfer_min_yc or p_transfer_max_yc>1000000000
  or p_transfer_sender_fee_percent not between 0 and 10
  or p_football_min_stake_yc<1 or p_football_max_stake_yc<p_football_min_stake_yc
  or p_football_max_stake_yc>1000000000
  or p_football_bookmaker_margin_percent not between 0 and 20
  or p_football_max_accumulator_selections not between 1 and 30 then
  raise exception 'One or more economy settings are outside the allowed range';
 end if;
 select to_jsonb(s)-'id' into v_before from app_private.yarnhub_economy_settings s where id=1 for update;
 update app_private.yarnhub_economy_settings set
  yc_claim_amount=p_yc_claim_amount,yc_claim_interval_minutes=p_yc_claim_interval_minutes,
  gc_claim_amount=p_gc_claim_amount,gc_claim_interval_minutes=p_gc_claim_interval_minutes,
  transfer_min_yc=p_transfer_min_yc,transfer_max_yc=p_transfer_max_yc,
  transfer_sender_fee_percent=p_transfer_sender_fee_percent,
  football_min_stake_yc=p_football_min_stake_yc,football_max_stake_yc=p_football_max_stake_yc,
  football_bookmaker_margin_percent=p_football_bookmaker_margin_percent,
  football_max_accumulator_selections=p_football_max_accumulator_selections,
  updated_at=now(),updated_by=v_actor
 where id=1;
 select to_jsonb(s)-'id' into v_after from app_private.yarnhub_economy_settings s where id=1;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,before_state,after_state)
 values(v_actor,'economy_settings_updated','Owner updated future economy reward, transfer and Football Arena limits.',v_before,v_after);
 return jsonb_build_object('success',true,'settings',v_after);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_forum_autopost_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_result jsonb;
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  ) then raise exception 'Owner access required'; end if;
  select jsonb_build_object(
    'enabled',s.enabled,
    'last_run_at',s.last_run_at,
    'today_count',(select count(*) from app_private.yarnhub_owner_forum_autopost_log l where l.local_post_date=(now() at time zone 'Africa/Lagos')::date),
    'forum_count',(select count(*) from public.forum_categories),
    'recent_posts',coalesce((
      select jsonb_agg(jsonb_build_object('category',x.category,'title',x.title,'created_at',x.created_at,'post_type',x.post_type) order by x.created_at desc)
      from (
        select c.name as category,t.title,l.created_at,l.post_type
        from app_private.yarnhub_owner_forum_autopost_log l
        join public.forum_categories c on c.id=l.category_id
        join public.forum_topics t on t.id=l.topic_id
        order by l.created_at desc limit 10
      ) x
    ),'[]'::jsonb)
  ) into v_result
  from app_private.yarnhub_owner_forum_autopost_settings s where s.singleton=true;
  return coalesce(v_result,'{}'::jsonb);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_list_staff()
 RETURNS TABLE(user_id uuid, username text, display_name text, role text, assigned_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id = auth.uid() and r.role = 'owner'
  ) then
    raise exception 'Owner access required';
  end if;
  return query
    select p.id, p.username, p.display_name, r.role, r.assigned_at
    from app_private.yarnhub_platform_roles r
    join public.profiles p on p.id = r.user_id
    where r.role in ('admin','moderator')
    order by case r.role when 'admin' then 1 else 2 end, lower(p.username);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_remove_staff(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_target uuid;
  v_old_role text;
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id = auth.uid() and r.role = 'owner'
  ) then
    raise exception 'Owner access required';
  end if;
  select p.id into v_target from public.profiles p
  where lower(p.username) = lower(trim(coalesce(p_username,'')));
  if v_target is null then raise exception 'Member not found'; end if;
  select r.role into v_old_role from app_private.yarnhub_platform_roles r
  where r.user_id = v_target;
  if v_old_role = 'owner' then raise exception 'The permanent Owner cannot be removed'; end if;
  if v_old_role is null then raise exception 'This member has no platform staff role'; end if;
  delete from app_private.yarnhub_platform_roles where user_id = v_target;
  insert into app_private.yarnhub_platform_role_events(target_user_id,actor_user_id,action,old_role,new_role)
  values(v_target,auth.uid(),'removed',v_old_role,null);
  return jsonb_build_object('success',true,'username',lower(trim(p_username)));
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_run_forum_autopost()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  ) then raise exception 'Owner access required'; end if;
  return app_private.yarnhub_owner_forum_autopost_run();
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_set_forum_autopost_enabled(p_enabled boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  ) then raise exception 'Owner access required'; end if;
  update app_private.yarnhub_owner_forum_autopost_settings
  set enabled=p_enabled,updated_at=now() where singleton=true;
  return jsonb_build_object('success',true,'enabled',p_enabled);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_owner_set_wallet_freeze(p_user_id uuid, p_freeze boolean, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_actor uuid:=auth.uid(); v_before jsonb; v_after jsonb; v_username text;
begin
 if v_actor is null or not app_private.yarnhub_is_platform_owner() then
  raise exception 'Permanent Owner access required' using errcode='insufficient_privilege';
 end if;
 if p_user_id is null or p_freeze is null or char_length(trim(coalesce(p_reason,''))) not between 3 and 1000 then
  raise exception 'Member, action and a reason of at least 3 characters are required';
 end if;
 if p_user_id=v_actor then raise exception 'The Owner wallet cannot be frozen through member wallet controls'; end if;
 select username into v_username from public.profiles where id=p_user_id;
 if v_username is null then raise exception 'Member account not found'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance) values(p_user_id,0) on conflict(user_id) do nothing;
 select jsonb_build_object('wallet_frozen',wallet_frozen,'freeze_reason',freeze_reason,'balance',balance)
 into v_before from app_private.yarnhub_bonus_wallets where user_id=p_user_id for update;
 update app_private.yarnhub_bonus_wallets
 set wallet_frozen=p_freeze,freeze_reason=case when p_freeze then trim(p_reason) else null end,
     frozen_at=case when p_freeze then now() else null end,
     frozen_by=case when p_freeze then v_actor else null end,updated_at=now()
 where user_id=p_user_id;
 select jsonb_build_object('wallet_frozen',wallet_frozen,'freeze_reason',freeze_reason,'balance',balance)
 into v_after from app_private.yarnhub_bonus_wallets where user_id=p_user_id;
 insert into app_private.yarnhub_economy_admin_audit(actor_id,action,target_user_id,reason,before_state,after_state)
 values(v_actor,case when p_freeze then 'wallet_freeze' else 'wallet_unfreeze' end,p_user_id,trim(p_reason),v_before,v_after);
 return jsonb_build_object('success',true,'username',v_username,'wallet_frozen',p_freeze,'balance',v_after->'balance');
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_pick_farm_telegram_member()
 RETURNS TABLE(member_id uuid, username text, display_name text, is_online boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid:=auth.uid(); v_recipient uuid; v_previous uuid;
begin
 if v_user is null then raise exception 'Please sign in to choose a Telegram recipient.'; end if;
 select c.recipient_user_id into v_previous from public.yarnhub_farm_telegram_candidates c where c.sender_user_id=v_user;
 select p.id into v_recipient
 from public.profiles p
 where p.id<>v_user and (v_previous is null or p.id<>v_previous)
 and not exists(select 1 from public.user_blocks b where b.blocker_id=p.id and b.blocked_id=v_user)
 and not exists(select 1 from public.user_blocks b where b.blocker_id=v_user and b.blocked_id=p.id)
 order by pg_catalog.random() limit 1;
 if v_recipient is null then
  select p.id into v_recipient from public.profiles p
  where p.id<>v_user
  and not exists(select 1 from public.user_blocks b where b.blocker_id=p.id and b.blocked_id=v_user)
  and not exists(select 1 from public.user_blocks b where b.blocker_id=v_user and b.blocked_id=p.id)
  order by pg_catalog.random() limit 1;
 end if;
 if v_recipient is null then raise exception 'No other YarnHub member is available.'; end if;
 insert into public.yarnhub_farm_telegram_candidates(sender_user_id,recipient_user_id,selected_at,expires_at)
 values(v_user,v_recipient,pg_catalog.clock_timestamp(),pg_catalog.clock_timestamp()+interval '15 minutes')
 on conflict(sender_user_id) do update set recipient_user_id=excluded.recipient_user_id,selected_at=excluded.selected_at,expires_at=excluded.expires_at;
 return query
 select p.id,p.username,coalesce(nullif(p.display_name,''),p.username),
        coalesce(a.updated_at>pg_catalog.clock_timestamp()-interval '2 minutes',false)
 from public.profiles p left join public.yarnhub_member_activity a on a.user_id=p.id where p.id=v_recipient;
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_plant_crop(p_plot_id uuid, p_crop_key text)
 RETURNS yarnhub_farm_plots
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_plot public.yarnhub_farm_plots%rowtype;
  v_user uuid := (select auth.uid());
  v_farm_id uuid;
  v_key text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_crop_key, '')));
begin
  if v_user is null then
    raise exception 'Please sign in before planting a crop.';
  end if;

  select f.id into v_farm_id
  from public.yarnhub_farms f
  where f.user_id = v_user
  for update;

  if v_farm_id is null then
    raise exception 'Create your farm before planting a crop.';
  end if;

  if not exists (
    select 1 from app_private.yarnhub_farm_crop_unlocks u
    where u.farm_id = v_farm_id and u.user_id = v_user and u.crop_key = v_key
  ) then
    raise exception 'This crop is locked. Previously unlocked crops remain available permanently.';
  end if;

  update public.yarnhub_farm_plots p
  set crop_key = v_key, plot_status = 'planted'
  where p.id = p_plot_id and p.farm_id = v_farm_id
    and p.plot_status = 'empty' and p.crop_key is null and p.planted_at is null
  returning p.* into v_plot;

  if v_plot.id is null then
    raise exception 'This plot is unavailable or does not belong to your farm.';
  end if;

  return v_plot;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_publish_farm_news(p_title text, p_body text, p_category text DEFAULT 'announcement'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_author text;
  v_row public.yarnhub_farm_news%rowtype;
begin
  if v_uid is null then raise exception 'Please sign in to publish farm news.'; end if;
  v_role := public.yarnhub_get_my_chat_role();
  if coalesce(v_role,'member') not in ('owner','admin') then raise exception 'Only YarnHub administrators can publish Farm News.'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 5 and 100 then raise exception 'Title must be between 5 and 100 characters.'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 10 and 2500 then raise exception 'News must be between 10 and 2,500 characters.'; end if;
  if coalesce(p_category,'announcement') not in ('announcement','update','warning','event') then raise exception 'Choose a valid news category.'; end if;
  select coalesce(nullif(trim(display_name),''),nullif(trim(username),''),'YarnHub Admin')
    into v_author from public.profiles where id=v_uid;
  insert into public.yarnhub_farm_news(title,body,category,author_user_id,author_name,created_at,expires_at)
  values(trim(p_title),trim(p_body),coalesce(p_category,'announcement'),v_uid,coalesce(v_author,'YarnHub Admin'),now(),now()+interval '24 hours')
  returning * into v_row;
  return jsonb_build_object('id',v_row.id,'title',v_row.title,'created_at',v_row.created_at,'expires_at',v_row.expires_at,'message','Farm News published. It will expire automatically after 24 hours.');
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_purchase_vip(p_plan_code text)
 RETURNS TABLE(ok boolean, message text, balance bigint, expires_at timestamp with time zone, plan_code text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); price bigint; days_count integer; w bigint; current_m app_private.yarnhub_vip_memberships%rowtype; new_expiry timestamptz; tx_key text;
begin
 if uid is null then raise exception 'Please sign in.'; end if;
 if p_plan_code not in ('month_1','month_3','month_6','year_1','lifetime') then raise exception 'Invalid VIP plan.'; end if;
 price:=case p_plan_code when 'month_1' then 100 when 'month_3' then 250 when 'month_6' then 500 when 'year_1' then 800 when 'lifetime' then 2000 end;
 days_count:=case p_plan_code when 'month_1' then 30 when 'month_3' then 90 when 'month_6' then 180 when 'year_1' then 365 else null end;
 insert into app_private.yarnhub_gold_wallets(user_id,balance) values(uid,0) on conflict(user_id) do nothing;
 select gw.balance into w from app_private.yarnhub_gold_wallets gw where gw.user_id=uid for update;
 select * into current_m from app_private.yarnhub_vip_memberships where user_id=uid for update;
 if found and current_m.plan_code='lifetime' and (current_m.expires_at is null or current_m.expires_at>now()) then return query select false,'You already have Lifetime VIP.',w,current_m.expires_at,current_m.plan_code; return; end if;
 if w<price then return query select false,'You do not have enough Gold Coins.',w,current_m.expires_at,current_m.plan_code; return; end if;
 if p_plan_code='lifetime' then new_expiry:=null; else new_expiry:=greatest(now(),coalesce(current_m.expires_at,now()))+make_interval(days=>days_count); end if;
 update app_private.yarnhub_gold_wallets gw set balance=gw.balance-price,updated_at=now() where gw.user_id=uid returning gw.balance into w;
 tx_key:='vip-purchase-'||gen_random_uuid()::text;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key) values(uid,'gold_coins',-price,'purchase','VIP membership purchase',tx_key);
 insert into app_private.yarnhub_vip_memberships(user_id,plan_code,started_at,expires_at,auto_renew,next_renewal_at,updated_at)
 values(uid,p_plan_code,now(),new_expiry,false,null,now())
 on conflict(user_id) do update set plan_code=excluded.plan_code,
 started_at=case when app_private.yarnhub_vip_memberships.expires_at is null then excluded.started_at else app_private.yarnhub_vip_memberships.started_at end,
 expires_at=excluded.expires_at,auto_renew=false,next_renewal_at=null,updated_at=now();
 insert into app_private.yarnhub_vip_events(actor_id,event_type,plan_code,gold_coins,details) values(uid,'purchase',p_plan_code,price,jsonb_build_object('transaction_key',tx_key));
 return query select true,'VIP membership activated.',w,new_expiry,p_plan_code;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_rank_heartbeat()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
 uid uuid := (select auth.uid());
 p public.yarnhub_member_rank_progress%rowtype;
 added integer := 0;
 elapsed_seconds integer := 0;
 v_now timestamptz := clock_timestamp();
begin
 if uid is null then raise exception 'Sign in required'; end if;
 insert into public.yarnhub_member_rank_progress(user_id)
 values(uid) on conflict(user_id) do nothing;
 select * into p
 from public.yarnhub_member_rank_progress
 where user_id=uid
 for update;
 if p.last_heartbeat_at is not null then
   elapsed_seconds := greatest(0,floor(extract(epoch from (v_now-p.last_heartbeat_at)))::integer);
   if elapsed_seconds <= 1800 then
     added := elapsed_seconds;
   else
     added := 0;
   end if;
 end if;
 update public.yarnhub_member_rank_progress
 set active_seconds=active_seconds+added,
     last_heartbeat_at=v_now,
     updated_at=v_now
 where user_id=uid;
 perform app_private.yarnhub_refresh_member_rank(uid);
 return jsonb_build_object(
   'seconds_added',added,
   'active_seconds',p.active_seconds+added
 );
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_record_goal_activity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid; v_kind text; v_id uuid; v_points integer; v_goal record; v_total integer;
begin
 if tg_table_name='forum_topics' then v_user:=new.author_id; v_kind:='forum_topic'; v_id:=new.id; v_points:=3;
 else v_user:=new.author_id; v_kind:='forum_reply'; v_id:=new.id; v_points:=1;
 end if;
 if v_user is null then return new; end if;
 for v_goal in select id,target_points from public.yarnhub_community_goals where status='active' and starts_at<=now() and (ends_at is null or ends_at>now()) loop
  insert into public.yarnhub_goal_contributions(goal_id,user_id,source_type,source_id,points)
  values(v_goal.id,v_user,v_kind,v_id,v_points) on conflict(goal_id,source_type,source_id) do nothing;
  if found then
   select coalesce(sum(points),0) into v_total from public.yarnhub_goal_contributions where goal_id=v_goal.id;
   if v_total>=v_goal.target_points then
    update public.yarnhub_community_goals set status='completed',completed_at=now() where id=v_goal.id and status='active';
   end if;
  end if;
 end loop;
 return new;
end;$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_reply_guestbook(p_entry_id uuid, p_message text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
  v_profile_user_id uuid;
  v_message text := btrim(coalesce(p_message,''));
begin
  if v_actor is null then raise exception 'Sign in to reply'; end if;
  if char_length(v_message)<1 or char_length(v_message)>1000 then raise exception 'Reply must be between 1 and 1000 characters'; end if;
  select profile_user_id into v_profile_user_id from public.profile_guestbook where id=p_entry_id;
  if v_profile_user_id is null then raise exception 'Guestbook entry not found'; end if;
  if v_profile_user_id<>v_actor then raise exception 'Only the profile owner can reply to this guestbook entry'; end if;
  insert into public.profile_guestbook_replies(guestbook_entry_id,profile_user_id,author_id,message)
  values(p_entry_id,v_profile_user_id,v_actor,v_message)
  on conflict(guestbook_entry_id) do nothing;
  if not found then return jsonb_build_object('success',false,'reason','already_replied'); end if;
  return jsonb_build_object('success',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_reply_support_ticket(p_ticket_id uuid, p_message text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := auth.uid(); v_ticket public.yarnhub_support_tickets%rowtype; v_reply uuid; v_staff boolean;
begin
 if v_uid is null then raise exception 'Please sign in.'; end if;
 if length(trim(coalesce(p_message,''))) < 1 or length(trim(p_message)) > 5000 then raise exception 'Message must be between 1 and 5000 characters.'; end if;
 v_staff := public.yarnhub_is_support_staff();
 select * into v_ticket from public.yarnhub_support_tickets where id=p_ticket_id for update;
 if not found then raise exception 'Ticket not found.'; end if;
 if v_ticket.user_id <> v_uid and not v_staff then raise exception 'You do not have access to this ticket.'; end if;
 if v_ticket.status='closed' then raise exception 'This ticket is closed. Reopen it before replying.'; end if;
 insert into public.yarnhub_support_replies(ticket_id,author_id,message,is_staff)
 values(p_ticket_id,v_uid,trim(p_message),v_staff) returning id into v_reply;
 update public.yarnhub_support_tickets set status=case when v_staff then 'answered' else 'open' end, updated_at=now() where id=p_ticket_id;
 return v_reply;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_reset_profile_design()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid := auth.uid();
 v_previous_id uuid;
 v_previous_config jsonb := '{}'::jsonb;
 v_now timestamptz := clock_timestamp();
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 if not app_private.yarnhub_has_active_profile_premium(v_uid) then
   raise exception 'An active CL Premium membership is required.' using errcode='insufficient_privilege';
 end if;

 perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 918273));

 select s.active_design_id into v_previous_id
 from public.profile_customization_state s
 where s.user_id=v_uid
 for update;

 if v_previous_id is null then
   return jsonb_build_object('success',true,'active_design_id',null,'already_default',true,'recovery_saved',false);
 end if;

 select d.design_config into v_previous_config
 from public.profile_customization_designs d
 where d.id=v_previous_id and d.user_id=v_uid;
 v_previous_config:=coalesce(v_previous_config,'{}'::jsonb);

 insert into public.profile_customization_recovery
  (user_id,previous_design_id,previous_design_config,activated_design_id,activated_at,recovery_note)
 values(v_uid,v_previous_id,coalesce(v_previous_config,'{}'::jsonb),null,v_now,'Manual reset to default');

 insert into public.profile_customization_state(user_id,active_design_id,activated_at,updated_at)
 values(v_uid,null,v_now,v_now)
 on conflict(user_id) do update set active_design_id=null,activated_at=v_now,updated_at=v_now;

 return jsonb_build_object('success',true,'active_design_id',null,'reset_at',v_now,'recovery_saved',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_respond_farm_telegram(p_telegram_id uuid, p_accept boolean)
 RETURNS TABLE(result_status text, fp_transferred bigint, sender_wait_reduction_percent integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid(); v_t public.yarnhub_farm_telegrams%rowtype; v_farm public.yarnhub_farms%rowtype;
 v_plot public.yarnhub_farm_plots%rowtype; v_now timestamptz:=pg_catalog.clock_timestamp();
begin
 if v_user is null then raise exception 'Please sign in to respond to a Telegram.'; end if;
 select * into v_t from public.yarnhub_farm_telegrams t where t.id=p_telegram_id for update;
 if not found or v_t.recipient_user_id<>v_user then raise exception 'Telegram not found for your account.'; end if;
 if v_t.status<>'pending' then return query select v_t.status,0::bigint,0; return; end if;
 if v_t.expires_at<=v_now then
  update public.yarnhub_farm_telegrams set status='expired',responded_at=v_now where id=v_t.id;
  update public.yarnhub_farms set available_fp=available_fp+v_t.fp_amount,updated_at=v_now where id=v_t.sender_farm_id;
  return query select 'expired'::text,0::bigint,0; return;
 end if;
 if not p_accept then
  update public.yarnhub_farm_telegrams set status='rejected',responded_at=v_now where id=v_t.id;
  update public.yarnhub_farms set available_fp=available_fp+v_t.fp_amount,updated_at=v_now where id=v_t.sender_farm_id;
  return query select 'rejected'::text,0::bigint,0; return;
 end if;
 select * into v_plot from public.yarnhub_farm_plots p
 where p.id=v_t.plot_id and p.farm_id=v_t.sender_farm_id and p.crop_key=v_t.crop_key and p.planted_at=v_t.crop_planted_at
 for update;
 if not found then raise exception 'The sender crop is no longer available.'; end if;
 select * into v_farm from public.yarnhub_farms f where f.user_id=v_user for update;
 if not found then
  insert into public.yarnhub_farms(user_id,farm_name)
  values(v_user,'Farm-'||pg_catalog.substr(pg_catalog.replace(pg_catalog.gen_random_uuid()::text,'-',''),1,18))
  on conflict(user_id) do nothing;
  select * into v_farm from public.yarnhub_farms f where f.user_id=v_user for update;
 end if;
 update public.yarnhub_farms set available_fp=available_fp+v_t.fp_amount,updated_at=v_now where id=v_farm.id;
 update public.yarnhub_farm_plots
 set telegram_reduction_percent=50,
     harvest_ready_at=case when harvest_ready_at>v_now then v_now+((harvest_ready_at-v_now)/2) else harvest_ready_at end
 where id=v_plot.id and crop_key=v_t.crop_key and planted_at=v_t.crop_planted_at;
 update public.yarnhub_farm_telegrams set status='accepted',responded_at=v_now,accepted_at=v_now where id=v_t.id and status='pending';
 return query select 'accepted'::text,v_t.fp_amount,50;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_restore_profile_design(p_recovery_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_backup public.profile_customization_recovery%rowtype;
  v_current_id uuid;
  v_current_config jsonb := '{}'::jsonb;
  v_restore_id uuid;
  v_restore_name text;
  v_existing_config jsonb;
  v_now timestamptz := clock_timestamp();
  v_design_count integer;
begin
  if v_uid is null then raise exception 'Sign in required'; end if;
  if not app_private.yarnhub_has_active_profile_premium(v_uid) then
    raise exception 'An active CL Premium membership is required.' using errcode='insufficient_privilege';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 918273));

  select * into v_backup
  from public.profile_customization_recovery
  where id = p_recovery_id and user_id = v_uid
  for update;
  if not found then raise exception 'Recovery backup not found.'; end if;

  select active_design_id into v_current_id
  from public.profile_customization_state
  where user_id = v_uid
  for update;

  if v_current_id is not null then
    select design_config into v_current_config
    from public.profile_customization_designs
    where id = v_current_id and user_id = v_uid;
    v_current_config := coalesce(v_current_config, '{}'::jsonb);
  end if;

  insert into public.profile_customization_recovery
    (user_id, previous_design_id, previous_design_config, activated_design_id, activated_at, recovery_note)
  values
    (v_uid, v_current_id, coalesce(v_current_config, '{}'::jsonb), null, v_now, 'Automatic backup before recovery restore');

  if coalesce(v_backup.previous_design_config, '{}'::jsonb) = '{}'::jsonb then
    v_restore_id := null;
  else
    if v_backup.previous_design_id is not null then
      select id, design_name, design_config
      into v_restore_id, v_restore_name, v_existing_config
      from public.profile_customization_designs
      where id = v_backup.previous_design_id and user_id = v_uid
      for update;
    end if;

    if v_restore_id is not null then
      if v_existing_config is distinct from v_backup.previous_design_config then
        update public.profile_customization_designs
        set design_config = v_backup.previous_design_config,
            updated_at = v_now
        where id = v_restore_id and user_id = v_uid;
      end if;
    else
      select count(*) into v_design_count
      from public.profile_customization_designs
      where user_id = v_uid;
      if v_design_count >= 5 then
        raise exception 'Your five saved-design slots are full. Delete an unused draft before restoring this deleted design.';
      end if;

      insert into public.profile_customization_designs(user_id, design_name, design_config)
      values (v_uid, 'Recovered Design', v_backup.previous_design_config)
      returning id into v_restore_id;
    end if;
  end if;

  insert into public.profile_customization_state(user_id, active_design_id, activated_at, updated_at)
  values (v_uid, v_restore_id, v_now, v_now)
  on conflict(user_id) do update
  set active_design_id = excluded.active_design_id,
      activated_at = excluded.activated_at,
      updated_at = excluded.updated_at;

  return jsonb_build_object(
    'success', true,
    'active_design_id', v_restore_id,
    'restored_at', v_now,
    'recovery_saved', true
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_richest_members()
 RETURNS TABLE(rank_number bigint, username text, display_name text, avatar_url text, yc_balance bigint, rank_name text, is_immortal boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select row_number() over(order by w.balance desc,p.username asc),p.username,p.display_name,p.avatar_url,w.balance,
 case when exists(select 1 from public.yarnhub_special_status_awards s where s.user_id=p.id and s.status_name='Immortal' and s.is_active) then 'Immortal'
 else case coalesce(r.current_rank,1)
  when 1 then 'Newbie' when 2 then 'Explorer' when 3 then 'Regular' when 4 then 'Rising Star'
  when 5 then 'Elite' when 6 then 'Champion' when 7 then 'Legend' when 8 then 'Overlord'
  when 9 then 'Sovereign' when 10 then 'Unstoppable' else 'Newbie' end end,
 exists(select 1 from public.yarnhub_special_status_awards s where s.user_id=p.id and s.status_name='Immortal' and s.is_active)
 from app_private.yarnhub_bonus_wallets w join public.profiles p on p.id=w.user_id
 left join public.yarnhub_member_rank_progress r on r.user_id=p.id
 where w.balance>0 and p.username<>'system_1'
 order by w.balance desc,p.username asc limit 10;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_rps_create_challenge(p_opponent_id uuid, p_bet integer, p_message text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 uid uuid:=auth.uid();
 challenger_name text;
 opponent_name text;
 bal integer;
 mid uuid;
 lock_key text;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 if p_opponent_id is null or p_opponent_id=uid then raise exception 'Choose another member'; end if;
 if p_bet is null or p_bet<50 or p_bet>100000 then raise exception 'Bet must be between 50 and 100,000 Credits'; end if;
 if not exists(select 1 from public.profiles where id=p_opponent_id) then raise exception 'Member not found'; end if;

 -- Lock both participants in a stable order so concurrent challenges cannot
 -- create overlapping active matches for either participant.
 perform pg_advisory_xact_lock(hashtextextended(least(uid::text,p_opponent_id::text),0));
 perform pg_advisory_xact_lock(hashtextextended(greatest(uid::text,p_opponent_id::text),0));

 if exists(
   select 1 from app_private.yarnhub_rps_matches
   where status in ('pending','playing')
   and (challenger_id in (uid,p_opponent_id) or opponent_id in (uid,p_opponent_id))
 ) then
   raise exception 'One of these members already has an active RPS challenge. Finish or cancel it first';
 end if;

 insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at)
 values(uid,0,now()) on conflict(user_id) do nothing;
 update app_private.yarnhub_bonus_wallets
 set balance=balance-p_bet,updated_at=now()
 where user_id=uid and balance>=p_bet
 returning balance into bal;
 if not found then raise exception 'Not enough Credits for this bet'; end if;

 insert into app_private.yarnhub_rps_matches(challenger_id,opponent_id,bet,message)
 values(uid,p_opponent_id,p_bet,left(coalesce(p_message,''),300))
 returning id into mid;
 insert into app_private.yarnhub_wallet_transactions
 (user_id,currency,amount,transaction_type,source,source_key)
 values(uid,'credits',-p_bet,'bet','Rock Paper Scissors',mid::text||'-stake-'||uid::text);

 select username into challenger_name from public.profiles where id=uid;
 select username into opponent_name from public.profiles where id=p_opponent_id;
 return jsonb_build_object('id',mid,'status','pending','bet',p_bet,'balance',bal,'challenger',challenger_name,'opponent',opponent_name);
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_rps_make_move(p_match_id uuid, p_move text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); m app_private.yarnhub_rps_matches%rowtype; win uuid; result text; pot integer; bal integer;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 if p_move not in ('rock','paper','scissors') then raise exception 'Choose rock, paper or scissors'; end if;
 select * into m from app_private.yarnhub_rps_matches where id=p_match_id for update;
 if not found or uid not in (m.challenger_id,m.opponent_id) then raise exception 'Match not found'; end if;
 if m.status<>'playing' then raise exception 'This match is not accepting moves'; end if;
 if now()>=m.expires_at then raise exception 'The move deadline has passed'; end if;
 if uid=m.challenger_id then
   if m.challenger_move is not null then raise exception 'Your move is already locked'; end if;
   update app_private.yarnhub_rps_matches set challenger_move=p_move where id=m.id returning * into m;
 else
   if m.opponent_move is not null then raise exception 'Your move is already locked'; end if;
   update app_private.yarnhub_rps_matches set opponent_move=p_move where id=m.id returning * into m;
 end if;
 if m.challenger_move is null or m.opponent_move is null then
   return jsonb_build_object('status','waiting','your_move',p_move);
 end if;
 if m.challenger_move=m.opponent_move then win:=null; result:='draw';
 elsif (m.challenger_move='rock' and m.opponent_move='scissors') or (m.challenger_move='paper' and m.opponent_move='rock') or (m.challenger_move='scissors' and m.opponent_move='paper') then win:=m.challenger_id; result:='challenger_won';
 else win:=m.opponent_id; result:='opponent_won'; end if;
 pot:=m.bet*2;
 if win is null then
   update app_private.yarnhub_bonus_wallets set balance=balance+m.bet,updated_at=now() where user_id in (m.challenger_id,m.opponent_id);
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
   values(m.challenger_id,'credits',m.bet,'refund','RPS draw',m.id::text||'-draw-'||m.challenger_id::text),
         (m.opponent_id,'credits',m.bet,'refund','RPS draw',m.id::text||'-draw-'||m.opponent_id::text)
   on conflict do nothing;
 else
   update app_private.yarnhub_bonus_wallets set balance=balance+pot,updated_at=now() where user_id=win returning balance into bal;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
   values(win,'credits',pot,'win','Rock Paper Scissors',m.id::text||'-win-'||win::text)
   on conflict do nothing;
 end if;
 update app_private.yarnhub_rps_matches set status='completed',winner_id=win,completed_at=now() where id=m.id;
 return jsonb_build_object('status','completed','result',result,'winner_id',win,'pot',pot,'challenger_move',m.challenger_move,'opponent_move',m.opponent_move);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_rps_respond(p_match_id uuid, p_accept boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); m app_private.yarnhub_rps_matches%rowtype; bal integer;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 select * into m from app_private.yarnhub_rps_matches where id=p_match_id for update;
 if not found or m.opponent_id<>uid then raise exception 'Challenge not found'; end if;
 if m.status<>'pending' then raise exception 'This challenge is no longer waiting'; end if;
 if now()>=m.expires_at then
   update app_private.yarnhub_rps_matches set status='expired',completed_at=now() where id=m.id;
   update app_private.yarnhub_bonus_wallets set balance=balance+m.bet,updated_at=now() where user_id=m.challenger_id returning balance into bal;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
   values(m.challenger_id,'credits',m.bet,'refund','RPS expired',m.id::text||'-refund-'||m.challenger_id::text)
   on conflict do nothing;
   return jsonb_build_object('status','expired');
 end if;
 if not p_accept then
   update app_private.yarnhub_rps_matches set status='declined',completed_at=now() where id=m.id;
   update app_private.yarnhub_bonus_wallets set balance=balance+m.bet,updated_at=now() where user_id=m.challenger_id;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
   values(m.challenger_id,'credits',m.bet,'refund','RPS declined',m.id::text||'-refund-'||m.challenger_id::text)
   on conflict do nothing;
   return jsonb_build_object('status','declined');
 end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at) values(uid,0,now()) on conflict(user_id) do nothing;
 update app_private.yarnhub_bonus_wallets set balance=balance-m.bet,updated_at=now() where user_id=uid and balance>=m.bet returning balance into bal;
 if not found then raise exception 'Not enough Credits to accept this challenge'; end if;
 update app_private.yarnhub_rps_matches set status='playing',accepted_at=now(),expires_at=now()+interval '2 minutes' where id=m.id;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(uid,'credits',-m.bet,'bet','Rock Paper Scissors',m.id::text||'-stake-'||uid::text);
 return jsonb_build_object('status','playing','bet',m.bet,'balance',bal,'match_id',m.id);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_rps_staff_reports()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare outdata jsonb;
begin
 if auth.uid() is null or not public.yarnhub_is_support_staff() then raise exception 'Staff access required'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'type',r.report_type,'reason',r.reason,'details',r.details,'status',r.status,'created_at',r.created_at,'message_id',r.message_id,'reporter',pr.username,'target',pt.username,'message',gm.body) order by r.created_at desc),'[]'::jsonb)
 into outdata
 from app_private.yarnhub_rps_reports r
 join public.profiles pr on pr.id=r.reporter_id
 join public.profiles pt on pt.id=r.target_user_id
 left join public.game_room_messages gm on gm.id=r.message_id;
 return outdata;
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_rps_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); rec record; inserted_id bigint; refund_uid uuid; challenges jsonb;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 for rec in select * from app_private.yarnhub_rps_matches
  where status in ('pending','playing') and expires_at<=now() and (challenger_id=uid or opponent_id=uid)
  for update
 loop
  update app_private.yarnhub_rps_matches set status='expired',completed_at=now() where id=rec.id;
  if rec.status='pending' then
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
   values(rec.challenger_id,'credits',rec.bet,'refund','RPS expired',rec.id::text||'-refund-'||rec.challenger_id::text)
   on conflict(user_id,currency,source_key) do nothing returning id into inserted_id;
   if inserted_id is not null then update app_private.yarnhub_bonus_wallets set balance=balance+rec.bet,updated_at=now() where user_id=rec.challenger_id; end if;
   inserted_id:=null;
  else
   foreach refund_uid in array array[rec.challenger_id,rec.opponent_id] loop
    insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
    values(refund_uid,'credits',rec.bet,'refund','RPS timed out',rec.id::text||'-timeout-refund-'||refund_uid::text)
    on conflict(user_id,currency,source_key) do nothing returning id into inserted_id;
    if inserted_id is not null then update app_private.yarnhub_bonus_wallets set balance=balance+rec.bet,updated_at=now() where user_id=refund_uid; end if;
    inserted_id:=null;
   end loop;
  end if;
 end loop;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',m.id,'bet',m.bet,'status',m.status,'message',m.message,'created_at',m.created_at,'expires_at',m.expires_at,
  'is_challenger',m.challenger_id=uid,'challenger_id',m.challenger_id,'opponent_id',m.opponent_id,
  'challenger_name',pc.username,'opponent_name',po.username,
  'your_move',case when m.challenger_id=uid then m.challenger_move else m.opponent_move end,
  'opponent_moved',case when m.challenger_id=uid then m.opponent_move is not null else m.challenger_move is not null end,
  'challenger_move',case when m.status='completed' then m.challenger_move else null end,
  'opponent_move',case when m.status='completed' then m.opponent_move else null end,
  'winner_id',m.winner_id,'result',case when m.status='completed' then case when m.winner_id is null then 'draw' when m.winner_id=uid then 'won' else 'lost' end else null end
 ) order by m.created_at desc),'[]'::jsonb) into challenges
 from app_private.yarnhub_rps_matches m
 join public.profiles pc on pc.id=m.challenger_id join public.profiles po on po.id=m.opponent_id
 where (m.challenger_id=uid or m.opponent_id=uid) and m.created_at>now()-interval '7 days';
 return jsonb_build_object('challenges',challenges);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_rps_submit_report(p_target_user_id uuid, p_report_type text, p_reason text, p_details text DEFAULT ''::text, p_message_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); rid uuid;
begin
 if uid is null then raise exception 'Sign in required'; end if;
 if p_target_user_id is null or p_target_user_id=uid then raise exception 'Choose another member'; end if;
 if p_report_type not in ('member_expose','chat_post') then raise exception 'Invalid report type'; end if;
 if length(trim(coalesce(p_reason,'')))<3 then raise exception 'Please select or enter a reason'; end if;
 if not exists(select 1 from public.profiles where id=p_target_user_id) then raise exception 'Member not found'; end if;
 if p_report_type='chat_post' then
  if p_message_id is null or not exists(select 1 from public.game_room_messages where id=p_message_id and user_id=p_target_user_id and room_slug='rock-paper-scissors') then
   raise exception 'That room post could not be found';
  end if;
 elsif p_message_id is not null then raise exception 'Invalid report details'; end if;
 if exists(select 1 from app_private.yarnhub_rps_reports where reporter_id=uid and target_user_id=p_target_user_id and report_type=p_report_type and created_at>now()-interval '2 minutes' and (message_id is not distinct from p_message_id)) then
  raise exception 'You have already submitted this report';
 end if;
 insert into app_private.yarnhub_rps_reports(reporter_id,target_user_id,report_type,message_id,reason,details)
 values(uid,p_target_user_id,p_report_type,p_message_id,left(trim(p_reason),120),left(trim(coalesce(p_details,'')),1000)) returning id into rid;
 return jsonb_build_object('success',true,'report_id',rid);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_run_birthday_automation()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_today date := (now() at time zone 'Africa/Lagos')::date;
  v_reminders integer := 0;
  v_posts integer := 0;
begin
  insert into public.yarnhub_birthday_photo_requests(user_id,birthday_year,birthday_date)
  select e.user_id,
         extract(year from (v_today + 2))::integer,
         make_date(extract(year from (v_today + 2))::integer, extract(month from e.birthday_date)::integer, extract(day from e.birthday_date)::integer)
  from public.yarnhub_celebration_events e
  where extract(month from e.birthday_date) = extract(month from (v_today + 2))
    and extract(day from e.birthday_date) = extract(day from (v_today + 2))
  on conflict (user_id,birthday_year) do nothing;
  get diagnostics v_reminders = row_count;

  insert into public.yarnhub_birthday_posts(user_id,birthday_year,birthday_date,caption,image_url)
  select e.user_id,
         extract(year from v_today)::integer,
         v_today,
         '🎂 Happy Birthday, @' || p.username || '! The whole YarnHub community is celebrating you today. Drop your wishes below! 🎉',
         coalesce(r.photo_url, e.birthday_photo_url, p.avatar_url)
  from public.yarnhub_celebration_events e
  join public.profiles p on p.id=e.user_id
  left join public.yarnhub_birthday_photo_requests r
    on r.user_id=e.user_id and r.birthday_year=extract(year from v_today)::integer
  where extract(month from e.birthday_date)=extract(month from v_today)
    and extract(day from e.birthday_date)=extract(day from v_today)
  on conflict (user_id,birthday_year) do nothing;
  get diagnostics v_posts = row_count;

  return jsonb_build_object('lagos_date',v_today,'photo_requests_created',v_reminders,'birthday_posts_published',v_posts);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_save_nickname_color(p_color text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_color text := upper(trim(coalesce(p_color, '')));
begin
  if v_uid is null then
    raise exception 'Please sign in.';
  end if;
  if v_color !~ '^#[0-9A-F]{6}$' then
    raise exception 'Choose a valid six-digit HEX colour.';
  end if;
  if not exists (
    select 1 from app_private.yarnhub_vip_memberships m
    where m.user_id = v_uid and (m.expires_at is null or m.expires_at > now())
  ) then
    raise exception 'An active CL Premium membership is required.';
  end if;
  update public.profiles set nickname_color = v_color, updated_at = now()
  where id = v_uid;
  return v_color;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_save_premium_profile_locks(p_lock_latest_actions boolean, p_lock_guestbook boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Please sign in.'; end if;
  if not exists (
    select 1 from app_private.yarnhub_vip_memberships m
    where m.user_id=v_uid and (m.expires_at is null or m.expires_at>now())
  ) then raise exception 'An active CL Premium membership is required.'; end if;
  update public.profiles
  set premium_lock_latest_actions=coalesce(p_lock_latest_actions,false),
      premium_lock_guestbook=coalesce(p_lock_guestbook,false),
      updated_at=now()
  where id=v_uid;
  return jsonb_build_object(
    'lock_latest_actions',coalesce(p_lock_latest_actions,false),
    'lock_guestbook',coalesce(p_lock_guestbook,false)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_save_profile_privacy(p_field_visibility jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid(); v_created timestamptz; v_vip boolean:=false;
 v_trial boolean:=false; v_bad boolean; v_old jsonb;
begin
 if v_uid is null then raise exception 'Please sign in.'; end if;
 if jsonb_typeof(p_field_visibility)<>'object' then raise exception 'Privacy settings must be an object.'; end if;
 select created_at into v_created from auth.users where id=v_uid;
 v_trial:=v_created is not null and now()<v_created+interval '10 minutes';
 select exists(select 1 from app_private.yarnhub_vip_memberships where user_id=v_uid and (expires_at is null or expires_at>now())) into v_vip;
 select field_visibility into v_old from public.member_profile_privacy where user_id=v_uid;
 if v_old is null then v_old:='{"real_name":"private","city":"private","mood":"public","motto":"public","signature":"public","likes_text":"public","dislikes_text":"public","good_habits":"private","bad_habits":"private","music":"public","sport":"public","profession":"members","about_me":"public"}'::jsonb; end if;
 select exists(select 1 from jsonb_each_text(p_field_visibility) e where e.key not in ('real_name','city','mood','motto','signature','likes_text','dislikes_text','good_habits','bad_habits','music','sport','profession','about_me') or e.value not in ('public','members','private','friends')) into v_bad;
 if v_bad then raise exception 'One or more privacy settings are invalid.'; end if;
 if not (v_vip or v_trial) and exists(select 1 from jsonb_each_text(p_field_visibility) e where e.value='friends' and v_old->>e.key is distinct from 'friends') then
  raise exception 'Friends-only visibility is a VIP privacy feature. Your free trial may have expired.';
 end if;
 insert into public.member_profile_privacy(user_id,field_visibility,updated_at) values(v_uid,p_field_visibility,now())
 on conflict(user_id) do update set field_visibility=excluded.field_visibility,updated_at=now();
 return jsonb_build_object('success',true,'trial_active',v_trial,'is_vip',v_vip);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_sell_farm_animal()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := (select auth.uid()); v_animal public.yarnhub_farm_animals%rowtype; v_farm public.yarnhub_farms%rowtype; v_name text;
begin
 if v_uid is null then raise exception 'Sign in first.'; end if;
 select * into v_animal from public.yarnhub_farm_animals where user_id=v_uid for update;
 if v_animal.id is null then raise exception 'You do not own an animal.'; end if;
 select animal_name into v_name from public.yarnhub_animal_catalog where animal_key=v_animal.animal_key;
 select * into v_farm from public.yarnhub_farms where user_id=v_uid for update;
 update public.yarnhub_farms set available_fp=available_fp+5000,lifetime_fp=lifetime_fp+5000,updated_at=now() where id=v_farm.id;
 delete from public.yarnhub_farm_animals where id=v_animal.id;
 return jsonb_build_object('ok',true,'earned_fp',5000,'message',v_name||' sold. You earned 5,000 FP.');
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_sell_harvested_crop(p_inventory_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
  v_item app_private.yarnhub_farm_harvest_inventory%rowtype;
  v_farm public.yarnhub_farms%rowtype;
  v_sale_id bigint;
  v_plot_id uuid;
  v_now timestamptz := pg_catalog.clock_timestamp();
begin
  if v_user is null then raise exception 'Please sign in to sell your crop.'; end if;
  select i.* into v_item from app_private.yarnhub_farm_harvest_inventory i
  where i.id=p_inventory_id and i.user_id=v_user for update;
  if not found then raise exception 'Harvested crop not found.'; end if;
  if v_item.sold_at is not null then raise exception 'This crop has already been sold.'; end if;
  if v_item.sell_available_at > v_now then
    raise exception 'This crop can be sold in % seconds.',greatest(1,ceil(extract(epoch from (v_item.sell_available_at-v_now)))::integer);
  end if;
  select f.* into v_farm from public.yarnhub_farms f
  where f.id=v_item.farm_id and f.user_id=v_user for update;
  if not found then raise exception 'Your farm could not be found.'; end if;
  v_plot_id:=coalesce(v_item.source_plot_id,(select p.id from public.yarnhub_farm_plots p where p.farm_id=v_item.farm_id order by p.plot_number limit 1));
  if v_plot_id is null then raise exception 'A farm field is required to complete this sale.'; end if;
  update app_private.yarnhub_farm_harvest_inventory set sold_at=v_now
  where id=v_item.id and sold_at is null;
  if not found then raise exception 'This crop has already been sold.'; end if;
  insert into app_private.yarnhub_farm_harvest_sales
    (user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_awarded,member_day_points_awarded,sold_at)
  values (v_user,v_item.farm_id,v_plot_id,v_item.crop_key,v_item.crop_planted_at,v_item.reward_fp,5,v_now)
  on conflict (plot_id,crop_planted_at) do nothing returning id into v_sale_id;
  if v_sale_id is null then raise exception 'A sale record already exists for this harvest.'; end if;

  update public.yarnhub_farms
  set available_fp=available_fp+v_item.reward_fp,
      level=level+1,
      updated_at=v_now
  where id=v_farm.id;

  insert into app_private.yarnhub_member_day_points(competition_date,user_id,farm_sale_points)
  values ((v_now at time zone 'Africa/Lagos')::date,v_user,5)
  on conflict (competition_date,user_id) do update
  set farm_sale_points=app_private.yarnhub_member_day_points.farm_sale_points+5,updated_at=v_now;

  return pg_catalog.jsonb_build_object('success',true,'sale_id',v_sale_id,'inventory_id',v_item.id,
    'crop_key',v_item.crop_key,'farm_points_awarded',v_item.reward_fp,'member_day_points_awarded',5,
    'available_fp',v_farm.available_fp+v_item.reward_fp,'level',v_farm.level+1,'sold_at',v_now);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_send_farm_telegram(p_plot_id uuid)
 RETURNS TABLE(telegram_id uuid, recipient_display_name text, crop text, fp_cost bigint, crop_value_fp bigint, expires_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid:=auth.uid(); v_farm public.yarnhub_farms%rowtype; v_plot public.yarnhub_farm_plots%rowtype;
 v_recipient uuid; v_recipient_name text; v_reward bigint; v_cost bigint; v_id uuid; v_expiry timestamptz; v_candidate_expiry timestamptz;
begin
 if v_user is null then raise exception 'Please sign in to send a Telegram.'; end if;
 select c.recipient_user_id,c.expires_at into v_recipient,v_candidate_expiry from public.yarnhub_farm_telegram_candidates c where c.sender_user_id=v_user for update;
 if v_recipient is null or v_candidate_expiry<=pg_catalog.clock_timestamp() then raise exception 'Your random recipient has expired. Reload to get another member.'; end if;
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id where p.id=p_plot_id and f.user_id=v_user for update of p;
 if not found then raise exception 'Crop plot not found.'; end if;
 if v_plot.crop_key is null or v_plot.planted_at is null then raise exception 'This plot has no active crop.'; end if;
 if v_plot.growth_progress<100 or v_plot.plot_status<>'mature' or v_plot.growth_completed_at is null then raise exception 'Your crop must reach 100%% growth before you can send a Telegram.'; end if;
 if exists(select 1 from public.yarnhub_farm_telegrams t where t.plot_id=v_plot.id and t.crop_planted_at=v_plot.planted_at and t.status<>'cancelled') then raise exception 'A Telegram has already been sent for this crop.'; end if;
 select c.harvest_reward_fp into v_reward from public.yarnhub_farm_crop_catalog c where c.crop_key=v_plot.crop_key and c.active=true;
 if v_reward is null or v_reward<=0 then raise exception 'Crop value is unavailable.'; end if;
 v_cost:=ceil(v_reward*0.30)::bigint;
 select f.* into v_farm from public.yarnhub_farms f where f.user_id=v_user for update;
 if not found then raise exception 'Your farm could not be found.'; end if;
 if v_farm.available_fp<v_cost then raise exception using message='You need '||v_cost::text||' FP to send this Telegram.'; end if;
 select coalesce(nullif(p.display_name,''),p.username) into v_recipient_name from public.profiles p where p.id=v_recipient
 and not exists(select 1 from public.user_blocks b where b.blocker_id=p.id and b.blocked_id=v_user)
 and not exists(select 1 from public.user_blocks b where b.blocker_id=v_user and b.blocked_id=p.id);
 if v_recipient_name is null then raise exception 'The selected member is no longer available. Reload to get another member.'; end if;
 update public.yarnhub_farms set available_fp=available_fp-v_cost,updated_at=pg_catalog.clock_timestamp() where id=v_farm.id;
 v_expiry:=pg_catalog.clock_timestamp()+interval '24 hours';
 insert into public.yarnhub_farm_telegrams(sender_user_id,recipient_user_id,sender_farm_id,sender_farm_name_snapshot,plot_id,crop_key,crop_planted_at,fp_amount,crop_reward_fp,expires_at)
 values(v_user,v_recipient,v_farm.id,v_farm.farm_name,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_cost,v_reward,v_expiry) returning id into v_id;
 delete from public.yarnhub_farm_telegram_candidates where sender_user_id=v_user;
 return query select v_id,v_recipient_name,v_plot.crop_key,v_cost,v_reward,v_expiry;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_send_farm_telegram_to(p_plot_id uuid, p_recipient_id uuid)
 RETURNS TABLE(telegram_id uuid, recipient_display_name text, crop text, fp_cost bigint, expires_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ begin raise exception 'Recipient selection is randomized by YarnHub. Use the system Telegram sender.'; end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_send_member_currency(p_recipient_username text, p_currency text, p_amount bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_currency text:=lower(trim(p_currency));
begin
 if v_currency not in ('credits','yarnhub_coins') then
  raise exception 'Gold Coins cannot be transferred between members';
 end if;
 return public.yarnhub_transfer_yc(p_recipient_username,p_amount);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_set_confession_expiry()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if new.status='approved' and (tg_op='INSERT' or old.status is distinct from 'approved') then
  new.published_at=now();
  new.expires_at=now()+interval '7 hours';
 elsif new.status<>'approved' then
  new.published_at=null;
  new.expires_at=null;
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_set_member_activity(p_page text, p_conversation_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_label text;
  v_peer uuid;
  v_name text;
begin
  if v_uid is null then raise exception 'Sign in required'; end if;
  case lower(coalesce(p_page,''))
    when 'private_chat' then
      if p_conversation_id is null then raise exception 'Conversation required'; end if;
      select case when c.user_one=v_uid then c.user_two else c.user_one end
        into v_peer
      from public.conversations c
      where c.id=p_conversation_id and (c.user_one=v_uid or c.user_two=v_uid);
      if v_peer is null then raise exception 'Conversation unavailable'; end if;
      select coalesce(nullif(p.display_name,''),p.username,'YarnHub member')
        into v_name from public.profiles p where p.id=v_peer;
      v_label:='Chatting with '||coalesce(v_name,'YarnHub member');
    when 'inbox' then v_label:='In Inbox';
    when 'clubs' then v_label:='Browsing Clubs';
    when 'forum' then v_label:='Browsing the Forum';
    when 'profile' then v_label:='Viewing a Profile';
    when 'games' then v_label:='Playing a Game';
    when 'settings' then v_label:='In Settings';
    when 'dashboard' then v_label:='On the Dashboard';
    when 'downloads' then v_label:='Browsing Downloads';
    else v_label:='Browsing YarnHub';
  end case;
  insert into public.yarnhub_member_activity(user_id,activity_label,conversation_id,updated_at)
  values(v_uid,v_label,case when lower(p_page)='private_chat' then p_conversation_id else null end,clock_timestamp())
  on conflict(user_id) do update set
    activity_label=excluded.activity_label,
    conversation_id=excluded.conversation_id,
    updated_at=excluded.updated_at;
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_set_vip_auto_renew(p_enabled boolean)
 RETURNS TABLE(ok boolean, message text, auto_renew boolean, next_renewal_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); m app_private.yarnhub_vip_memberships%rowtype;
begin
 if uid is null then raise exception 'Please sign in.'; end if;
 select * into m from app_private.yarnhub_vip_memberships where user_id=uid for update;
 if not found or m.plan_code='lifetime' or (m.expires_at is not null and m.expires_at<=now()) then
   return query select false,'An active renewable VIP plan is required.',false,null::timestamptz; return;
 end if;
 update app_private.yarnhub_vip_memberships set auto_renew=p_enabled,
 next_renewal_at=case when p_enabled then expires_at else null end,updated_at=now()
 where user_id=uid returning * into m;
 insert into app_private.yarnhub_vip_events(actor_id,event_type,plan_code,details)
 values(uid,'auto_renew_changed',m.plan_code,jsonb_build_object('enabled',p_enabled));
 return query select true,case when p_enabled then 'Automatic renewal enabled.' else 'Automatic renewal disabled.' end,m.auto_renew,m.next_renewal_at;
end; $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_add_comment(p_shout_id bigint, p_content text, p_parent_comment_id bigint DEFAULT NULL::bigint, p_image_path text DEFAULT NULL::text)
 RETURNS TABLE(comment_id bigint, created_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); cid bigint;
begin
 if uid is null then raise exception 'Sign in to comment.'; end if;
 if char_length(btrim(coalesce(p_content,''))) not between 1 and 500 and p_image_path is null then raise exception 'Write a comment or attach a photo.'; end if;
 if char_length(btrim(coalesce(p_content,'')))>500 then raise exception 'A comment must contain 1 to 500 characters.'; end if;
 if not exists(select 1 from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now()) then raise exception 'This Shout is no longer available.'; end if;
 if p_parent_comment_id is not null and not exists(select 1 from app_private.yarnhub_shout_comments c where c.id=p_parent_comment_id and c.shout_id=p_shout_id) then raise exception 'That comment cannot be replied to.'; end if;
 if p_image_path is not null and p_image_path not like uid::text||'/%' then raise exception 'Invalid comment image path.'; end if;
 insert into app_private.yarnhub_shout_comments(shout_id,user_id,parent_comment_id,content,image_path)
 values(p_shout_id,uid,p_parent_comment_id,btrim(coalesce(p_content,'')),p_image_path)
 returning id,app_private.yarnhub_shout_comments.created_at into cid,created_at;
 return query select cid,created_at;
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_comment_list(p_shout_id bigint)
 RETURNS TABLE(id bigint, parent_comment_id bigint, user_id uuid, username text, display_name text, content text, created_at timestamp with time zone, avatar_url text, like_count bigint, liked boolean, image_path text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select c.id,c.parent_comment_id,c.user_id,p.username,p.display_name,c.content,c.created_at,p.avatar_url,
   (select count(*) from app_private.yarnhub_shout_comment_likes l where l.comment_id=c.id),
   (auth.uid() is not null and exists(select 1 from app_private.yarnhub_shout_comment_likes l where l.comment_id=c.id and l.user_id=auth.uid())),
   c.image_path
 from app_private.yarnhub_shout_comments c join public.profiles p on p.id=c.user_id
 where c.shout_id=p_shout_id and exists(select 1 from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now())
 order by c.created_at desc limit 100
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_comment_report(p_comment_id bigint, p_reason text DEFAULT 'Other'::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid();
begin
 if uid is null then raise exception 'Sign in to report a comment.'; end if;
 if not exists(select 1 from app_private.yarnhub_shout_comments c join app_private.yarnhub_shouts s on s.id=c.shout_id where c.id=p_comment_id and s.expires_at>now()) then raise exception 'This comment is no longer available.'; end if;
 insert into app_private.yarnhub_shout_comment_reports(comment_id,reporter_id,reason) values(p_comment_id,uid,left(coalesce(nullif(btrim(p_reason),''),'Other'),80)) on conflict(comment_id,reporter_id) do nothing;
 return true;
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_comment_toggle_like(p_comment_id bigint)
 RETURNS TABLE(liked boolean, like_count bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); sid bigint;
begin
 if uid is null then raise exception 'Sign in to like a comment.'; end if;
 select c.shout_id into sid from app_private.yarnhub_shout_comments c join app_private.yarnhub_shouts s on s.id=c.shout_id
 where c.id=p_comment_id and s.expires_at>now();
 if sid is null then raise exception 'This comment is no longer available.'; end if;
 if exists(select 1 from app_private.yarnhub_shout_comment_likes where comment_id=p_comment_id and user_id=uid) then
  delete from app_private.yarnhub_shout_comment_likes where comment_id=p_comment_id and user_id=uid;
  return query select false,(select count(*) from app_private.yarnhub_shout_comment_likes where comment_id=p_comment_id); return;
 end if;
 insert into app_private.yarnhub_shout_comment_likes(comment_id,user_id) values(p_comment_id,uid) on conflict do nothing;
 return query select true,(select count(*) from app_private.yarnhub_shout_comment_likes where comment_id=p_comment_id);
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_comments_feed(p_limit integer DEFAULT 50)
 RETURNS TABLE(comment_id bigint, shout_id bigint, comment_content text, comment_created_at timestamp with time zone, commenter_username text, commenter_display_name text, shout_content text, shout_username text, shout_display_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select c.id,c.shout_id,c.content,c.created_at,cp.username,cp.display_name,s.content,sp.username,sp.display_name
 from app_private.yarnhub_shout_comments c
 join app_private.yarnhub_shouts s on s.id=c.shout_id and s.expires_at>now()
 join public.profiles cp on cp.id=c.user_id
 join public.profiles sp on sp.id=s.user_id
 order by c.created_at desc limit greatest(1,least(coalesce(p_limit,50),100))
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_count()
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select count(*)::bigint from app_private.yarnhub_shouts s where s.expires_at>now()
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_interactions(p_shout_id bigint)
 RETURNS TABLE(like_count bigint, comment_count bigint, repost_count bigint, liked boolean, reposted boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid();
begin
 return query select
 (select count(*) from app_private.yarnhub_shout_likes where shout_id=p_shout_id),
 (select count(*) from app_private.yarnhub_shout_comments where shout_id=p_shout_id),
 (select count(*) from app_private.yarnhub_shout_reposts where shout_id=p_shout_id),
 (uid is not null and exists(select 1 from app_private.yarnhub_shout_likes where shout_id=p_shout_id and user_id=uid)),
 (uid is not null and exists(select 1 from app_private.yarnhub_shout_reposts where shout_id=p_shout_id and user_id=uid));
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_likes_feed(p_limit integer DEFAULT 50)
 RETURNS TABLE(shout_id bigint, shout_content text, shout_created_at timestamp with time zone, shout_username text, shout_display_name text, liker_username text, liker_display_name text, liked_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select s.id,s.content,s.created_at,sp.username,sp.display_name,lp.username,lp.display_name,l.created_at
 from app_private.yarnhub_shout_likes l
 join app_private.yarnhub_shouts s on s.id=l.shout_id and s.expires_at>now()
 join public.profiles sp on sp.id=s.user_id
 join public.profiles lp on lp.id=l.user_id
 order by l.created_at desc limit greatest(1,least(coalesce(p_limit,50),100))
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_list(p_limit integer DEFAULT 4, p_offset integer DEFAULT 0)
 RETURNS TABLE(id bigint, user_id uuid, username text, display_name text, avatar_url text, content text, image_path text, created_at timestamp with time zone, expires_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 delete from app_private.yarnhub_shouts s where s.expires_at<=now();
 return query select s.id,s.user_id,p.username,p.display_name,p.avatar_url,s.content,s.image_path,s.created_at,s.expires_at
 from app_private.yarnhub_shouts s join public.profiles p on p.id=s.user_id
 where s.expires_at>now() order by s.created_at desc,s.id desc
 limit greatest(1,least(coalesce(p_limit,4),50)) offset greatest(coalesce(p_offset,0),0);
end;$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_list_with_points(p_limit integer DEFAULT 4, p_offset integer DEFAULT 0)
 RETURNS TABLE(id bigint, user_id uuid, username text, display_name text, avatar_url text, content text, image_path text, created_at timestamp with time zone, expires_at timestamp with time zone, member_day_points integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 delete from app_private.yarnhub_shouts s where s.expires_at<=now();
 return query
 select
  s.id,
  s.user_id,
  p.username,
  p.display_name,
  p.avatar_url,
  s.content,
  s.image_path,
  s.created_at,
  s.expires_at,
  (coalesce(points.total_points,0)+coalesce(points.farm_sale_points,0))::integer
 from app_private.yarnhub_shouts s
 join public.profiles p on p.id=s.user_id
 left join app_private.yarnhub_member_day_points points
  on points.user_id=s.user_id
  and points.competition_date=(now() at time zone 'Africa/Lagos')::date
 where s.expires_at>now()
 order by s.created_at desc,s.id desc
 limit greatest(1,least(coalesce(p_limit,4),50))
 offset greatest(coalesce(p_offset,0),0);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_moderate(p_shout_id bigint, p_action text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not exists (
   select 1 from app_private.yarnhub_platform_roles r
   where r.user_id=auth.uid() and r.role in ('owner','admin','moderator')
 ) then raise exception 'ShoutBox moderator access required'; end if;
 if p_action='remove' then
   delete from app_private.yarnhub_shouts where id=p_shout_id;
   return found;
 elsif p_action='dismiss' then
   delete from app_private.yarnhub_shout_reports where shout_id=p_shout_id;
   return found;
 else
   raise exception 'Unsupported moderation action';
 end if;
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_moderation_list(p_limit integer DEFAULT 50)
 RETURNS TABLE(report_id bigint, shout_id bigint, reason text, reported_at timestamp with time zone, reporter_username text, author_username text, author_display_name text, shout_content text, shout_created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null or not exists (
   select 1 from app_private.yarnhub_platform_roles r
   where r.user_id=auth.uid() and r.role in ('owner','admin','moderator')
 ) then raise exception 'ShoutBox moderator access required'; end if;
 return query
 select r.id,r.shout_id,r.reason,r.created_at,rp.username,ap.username,ap.display_name,s.content,s.created_at
 from app_private.yarnhub_shout_reports r
 join app_private.yarnhub_shouts s on s.id=r.shout_id
 join public.profiles rp on rp.id=r.reporter_id
 join public.profiles ap on ap.id=s.user_id
 order by r.created_at desc
 limit greatest(1,least(coalesce(p_limit,50),100));
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_notification_read(p_notification_id bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is null then raise exception 'Sign in required.'; end if;
 update app_private.yarnhub_shout_notifications set is_read=true where id=p_notification_id and recipient_id=auth.uid();
 return found;
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_notifications_list(p_limit integer DEFAULT 30)
 RETURNS TABLE(id bigint, shout_id bigint, notification_type text, message text, is_read boolean, created_at timestamp with time zone, actor_username text, actor_display_name text, link_url text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid();
begin
  if uid is null then raise exception 'Sign in to view notifications.'; end if;
  return query
  select n.id,n.shout_id,n.notification_type,n.message,n.is_read,n.created_at,
         p.username,p.display_name,n.link_url
  from app_private.yarnhub_shout_notifications n
  left join public.profiles p on p.id=n.actor_id
  where n.recipient_id=uid
  order by n.created_at desc
  limit greatest(1,least(coalesce(p_limit,30),100));
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_publish(p_content text, p_image_path text DEFAULT NULL::text)
 RETURNS TABLE(shout_id bigint, credits_balance integer, charged_credits integer, discounted_shouts_used integer, discounted_shouts_remaining integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user_id uuid:=auth.uid(); v_content text:=btrim(coalesce(p_content,'')); v_used integer:=0;
 v_cost integer; v_balance integer; v_shout_id bigint;
begin
 if v_user_id is null then raise exception 'Sign in to publish a Shout'; end if;
 if char_length(v_content)<1 or char_length(v_content)>2000 then raise exception 'A Shout must contain between 1 and 2,000 characters'; end if;
 if p_image_path is not null and split_part(p_image_path,'/',1)<>v_user_id::text then raise exception 'Invalid Shout image path'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance) values(v_user_id,0) on conflict(user_id) do nothing;
 select w.balance into v_balance from app_private.yarnhub_bonus_wallets w where w.user_id=v_user_id for update;
 select count(*)::integer into v_used from app_private.yarnhub_shouts s where s.user_id=v_user_id and s.created_at>now()-interval '24 hours';
 v_cost:=case when v_used<3 then 100 else 10000 end;
 if coalesce(v_balance,0)<v_cost then raise exception 'Not enough Credits. This Shout costs % Credits; your balance is %.',v_cost,coalesce(v_balance,0); end if;
 update app_private.yarnhub_bonus_wallets w set balance=w.balance-v_cost,updated_at=now() where w.user_id=v_user_id and w.balance>=v_cost returning w.balance into v_balance;
 if v_balance is null then raise exception 'Your Credits balance changed. Please try again.'; end if;
 insert into app_private.yarnhub_shouts(user_id,content,image_path) values(v_user_id,v_content,p_image_path) returning id into v_shout_id;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(v_user_id,'credits',-v_cost,'shout','YarnHub Shout','shout-'||v_shout_id::text);
 v_used:=v_used+1;
 return query select v_shout_id,v_balance,v_cost,least(v_used,3),greatest(0,3-v_used);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_report(p_shout_id bigint, p_reason text DEFAULT 'Other'::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid();
begin
 if uid is null then raise exception 'Sign in to report a Shout.'; end if;
 if not exists(select 1 from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now()) then
   raise exception 'This Shout is no longer available.';
 end if;
 insert into app_private.yarnhub_shout_reports(shout_id,reporter_id,reason)
 values(p_shout_id,uid,left(coalesce(nullif(btrim(p_reason),''),'Other'),80))
 on conflict(shout_id,reporter_id) do nothing;
 return true;
end
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_status()
 RETURNS TABLE(credits_balance integer, discounted_shouts_used integer, discounted_shouts_remaining integer, next_shout_cost integer, reset_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_used integer := 0;
  v_balance integer := 0;
begin
  if v_user_id is null then raise exception 'Sign in to check your Shout balance'; end if;
  insert into app_private.yarnhub_bonus_wallets(user_id,balance)
  values(v_user_id,0) on conflict(user_id) do nothing;
  select w.balance into v_balance
  from app_private.yarnhub_bonus_wallets w where w.user_id=v_user_id;
  select count(*)::integer into v_used
  from app_private.yarnhub_shouts s
  where s.user_id=v_user_id and s.created_at > now()-interval '24 hours';
  return query select coalesce(v_balance,0),least(v_used,3),greatest(0,3-v_used),
    case when v_used < 3 then 100 else 10000 end,
    now()+interval '24 hours';
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_tags_feed(p_limit integer DEFAULT 50)
 RETURNS TABLE(shout_id bigint, shout_content text, shout_created_at timestamp with time zone, shout_username text, shout_display_name text, tagged_username text, tagged_display_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select distinct s.id,s.content,s.created_at,sp.username,sp.display_name,tp.username,tp.display_name
 from app_private.yarnhub_shouts s
 join public.profiles sp on sp.id=s.user_id
 cross join lateral regexp_matches(s.content,'@([A-Za-z0-9_]{2,30})','g') as m(parts)
 join public.profiles tp on lower(tp.username)=lower(m.parts[1])
 where s.expires_at>now()
 order by s.created_at desc
 limit greatest(1,least(coalesce(p_limit,50),100))
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_toggle_like(p_shout_id bigint)
 RETURNS TABLE(liked boolean, like_count bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); owner_id uuid; actor_name text;
begin
 if uid is null then raise exception 'Sign in to like a Shout.'; end if;
 select s.user_id into owner_id from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now();
 if owner_id is null then raise exception 'This Shout is no longer available.'; end if;
 if exists(select 1 from app_private.yarnhub_shout_likes l where l.shout_id=p_shout_id and l.user_id=uid) then
  delete from app_private.yarnhub_shout_likes where shout_id=p_shout_id and user_id=uid;
  return query select false,(select count(*) from app_private.yarnhub_shout_likes where shout_id=p_shout_id); return;
 end if;
 insert into app_private.yarnhub_shout_likes(shout_id,user_id) values(p_shout_id,uid) on conflict do nothing;
 if owner_id<>uid then
  select coalesce(p.display_name,p.username) into actor_name from public.profiles p where p.id=uid;
  insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message)
  values(owner_id,uid,p_shout_id,'like',actor_name||' liked your Shout.');
 end if;
 return query select true,(select count(*) from app_private.yarnhub_shout_likes where shout_id=p_shout_id);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_toggle_repost(p_shout_id bigint)
 RETURNS TABLE(reposted boolean, repost_count bigint)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid:=auth.uid(); owner_id uuid; actor_name text;
begin
 if uid is null then raise exception 'Sign in to repost.'; end if;
 select s.user_id into owner_id from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now();
 if owner_id is null then raise exception 'This Shout is no longer available.'; end if;
 if exists(select 1 from app_private.yarnhub_shout_reposts r where r.shout_id=p_shout_id and r.user_id=uid) then
  delete from app_private.yarnhub_shout_reposts where shout_id=p_shout_id and user_id=uid;
  return query select false,(select count(*) from app_private.yarnhub_shout_reposts where shout_id=p_shout_id); return;
 end if;
 insert into app_private.yarnhub_shout_reposts(shout_id,user_id) values(p_shout_id,uid) on conflict do nothing;
 if owner_id<>uid then
  select coalesce(p.display_name,p.username) into actor_name from public.profiles p where p.id=uid;
  insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message)
  values(owner_id,uid,p_shout_id,'repost',actor_name||' reposted your Shout.');
 end if;
 return query select true,(select count(*) from app_private.yarnhub_shout_reposts where shout_id=p_shout_id);
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_top()
 RETURNS TABLE(id bigint, user_id uuid, username text, display_name text, avatar_url text, content text, image_path text, created_at timestamp with time zone, expires_at timestamp with time zone, like_count bigint, comment_count bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select s.id,s.user_id,p.username,p.display_name,p.avatar_url,s.content,s.image_path,s.created_at,s.expires_at,
   (select count(*) from app_private.yarnhub_shout_likes l where l.shout_id=s.id),
   (select count(*) from app_private.yarnhub_shout_comments c where c.shout_id=s.id)
 from app_private.yarnhub_shouts s
 join public.profiles p on p.id=s.user_id
 where s.expires_at>now()
 order by (select count(*) from app_private.yarnhub_shout_likes l where l.shout_id=s.id) desc,s.created_at desc,s.id desc
 limit 1
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_shout_top_with_points()
 RETURNS TABLE(id bigint, user_id uuid, username text, display_name text, avatar_url text, content text, image_path text, created_at timestamp with time zone, expires_at timestamp with time zone, like_count bigint, comment_count bigint, member_day_points integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select
  s.id,s.user_id,p.username,p.display_name,p.avatar_url,s.content,s.image_path,s.created_at,s.expires_at,
  (select count(*) from app_private.yarnhub_shout_likes l where l.shout_id=s.id),
  (select count(*) from app_private.yarnhub_shout_comments c where c.shout_id=s.id),
  (coalesce(points.total_points,0)+coalesce(points.farm_sale_points,0))::integer
 from app_private.yarnhub_shouts s
 join public.profiles p on p.id=s.user_id
 left join app_private.yarnhub_member_day_points points
  on points.user_id=s.user_id
  and points.competition_date=(now() at time zone 'Africa/Lagos')::date
 where s.expires_at>now()
 order by (select count(*) from app_private.yarnhub_shout_likes l where l.shout_id=s.id) desc,s.created_at desc,s.id desc
 limit 1
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_sign_guestbook(p_profile_user_id uuid, p_message text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
  v_message text := btrim(coalesce(p_message,''));
  v_now timestamptz := clock_timestamp();
  v_existing uuid;
begin
  if v_actor is null then raise exception 'Sign in to leave a guestbook message'; end if;
  if p_profile_user_id is null or p_profile_user_id=v_actor then raise exception 'You cannot sign your own guestbook'; end if;
  if char_length(v_message)<1 or char_length(v_message)>1000 then raise exception 'Message must be between 1 and 1000 characters'; end if;
  if not exists(select 1 from public.profiles where id=p_profile_user_id) then raise exception 'Member not found'; end if;
  if not app_private.yarnhub_can_read_profile_guestbook(p_profile_user_id) then
    raise exception 'This guestbook is private or unavailable';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_actor::text||':'||p_profile_user_id::text,0));
  select id into v_existing from public.profile_guestbook
  where profile_user_id=p_profile_user_id and author_id=v_actor
    and (created_at at time zone 'Africa/Lagos')::date=(v_now at time zone 'Africa/Lagos')::date
  limit 1;
  if v_existing is not null then
    return jsonb_build_object('success',false,'reason','daily_limit','message','You have already signed this guestbook today. You can leave another message tomorrow.');
  end if;
  insert into public.profile_guestbook(profile_user_id,author_id,message,created_at)
  values(p_profile_user_id,v_actor,v_message,v_now);
  return jsonb_build_object('success',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_start_bonus_wait(p_user_id uuid, p_is_logout boolean DEFAULT false)
 RETURNS TABLE(balance integer, next_available_at timestamp with time zone)
 LANGUAGE sql
 SET search_path TO ''
AS $function$ select * from app_private.yarnhub_start_bonus_wait(p_user_id, p_is_logout); $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_start_plot_action(p_plot_id uuid, p_action_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_user uuid := auth.uid();
 v_plot public.yarnhub_farm_plots%rowtype;
 v_cost bigint := 0;
 v_crop_value bigint;
 v_duration interval;
 v_last_started timestamptz;
 v_cooldown interval;
 v_wait_seconds integer;
begin
 if v_user is null then raise exception 'Please sign in to manage your farm.'; end if;
 if p_action_type is null or p_action_type not in ('water','fertilizer','boost') then
  raise exception 'Choose Water, Fertilizer or Farm Boost.';
 end if;

 select p.* into v_plot
 from public.yarnhub_farm_plots p
 join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id=v_user
 for update of p;
 if not found then raise exception 'Farm plot not found or access denied.'; end if;
 if v_plot.crop_key is null or v_plot.plot_status='empty' then raise exception 'Plant a crop before tending this plot.'; end if;
 if v_plot.growth_progress>=100 then raise exception 'This crop has completed its growth stage.'; end if;

 if p_action_type in ('water','fertilizer') then
  v_cooldown := case when p_action_type='water' then interval '5 minutes' else interval '10 minutes' end;
  select max(started_at) into v_last_started
  from public.yarnhub_farm_plot_actions
  where plot_id=p_plot_id and started_at>=v_plot.planted_at and action_type=p_action_type;
  if v_last_started is not null and v_last_started+v_cooldown>pg_catalog.now() then
   v_wait_seconds:=ceil(extract(epoch from(v_last_started+v_cooldown-pg_catalog.now())))::integer;
   raise exception '% can be used again in % seconds.',initcap(p_action_type),v_wait_seconds;
  end if;

  update public.yarnhub_farm_plots
  set growth_progress=least(100,growth_progress+10),
      growth_completed_at=case when least(100,growth_progress+10)>=100 then coalesce(growth_completed_at,pg_catalog.now()) else growth_completed_at end,
      plot_status=case when least(100,growth_progress+10)>=100 then 'mature' else plot_status end
  where id=p_plot_id returning * into v_plot;

  insert into public.yarnhub_farm_plot_actions(plot_id,action_type,started_at,completes_at,completed_at,fp_cost)
  values(p_plot_id,p_action_type,pg_catalog.now(),pg_catalog.now(),pg_catalog.now(),0);
  return public.yarnhub_get_plot_growth(p_plot_id);
 end if;

 select c.harvest_reward_fp into v_crop_value
 from public.yarnhub_farm_crop_catalog c
 where c.crop_key=v_plot.crop_key and c.active=true;
 if v_crop_value is null then raise exception 'The FP value for this crop is unavailable.'; end if;
 v_cost:=ceil(v_crop_value::numeric*0.20)::bigint;
 update public.yarnhub_farms set available_fp=available_fp-v_cost,updated_at=pg_catalog.now()
 where user_id=v_user and available_fp>=v_cost;
 if not found then raise exception 'You need % FP for a Farm Boost on this crop.',v_cost; end if;
 insert into public.yarnhub_farm_plot_actions(plot_id,action_type,started_at,completes_at,fp_cost)
 values(p_plot_id,'boost',pg_catalog.now(),pg_catalog.now()+interval '20 minutes',v_cost);
 return public.yarnhub_get_plot_growth(p_plot_id);
exception when unique_violation then
 raise exception 'A Farm Boost is already running. Wait for its countdown to finish.';
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_steal_farm_harvest(p_plot_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid := (select auth.uid()); v_plot public.yarnhub_farm_plots%rowtype;
 v_own_farm public.yarnhub_farms%rowtype; v_victim_farm public.yarnhub_farms%rowtype;
 v_reward bigint; v_ready timestamptz; v_now timestamptz := clock_timestamp(); v_last_seen timestamptz;
begin
 if v_uid is null then raise exception 'Sign in to attempt a robbery.'; end if;
 select * into v_own_farm from public.yarnhub_farms where user_id=v_uid for update;
 if not found then raise exception 'Create your own farm before attempting a robbery.'; end if;
 if exists(select 1 from app_private.yarnhub_farm_robberies where robber_user_id=v_uid and stolen_at>v_now-interval '24 hours') then
  raise exception 'You can successfully rob one harvest every 24 hours. Try again later.';
 end if;
 select p.* into v_plot from public.yarnhub_farm_plots p join public.yarnhub_farms f on f.id=p.farm_id
 where p.id=p_plot_id and f.user_id<>v_uid for update of p;
 if not found then raise exception 'That harvest is unavailable or belongs to your farm.'; end if;
 select f.* into v_victim_farm from public.yarnhub_farms f where f.id=v_plot.farm_id;
 select rp.last_heartbeat_at into v_last_seen
 from public.yarnhub_member_rank_progress rp
 where rp.user_id=v_victim_farm.user_id
 for update;
 if v_last_seen is null or v_last_seen > v_now-interval '5 hours 30 minutes' then
   raise exception 'The farm owner must be offline for at least 5 hours after the 30-minute grace period.';
 end if;
 if v_plot.crop_key is null or v_plot.planted_at is null or v_plot.growth_progress<100 or v_plot.growth_completed_at is null then raise exception 'Only fully grown, harvest-ready crops can be stolen.'; end if;
 v_ready:=coalesce(v_plot.harvest_ready_at,v_plot.growth_completed_at+
  (case v_plot.crop_key when 'chili' then interval '1 hour' when 'beet' then interval '2 hours' when 'pumpkin' then interval '3 hours' when 'pineapple' then interval '4 hours' when 'apple' then interval '5 hours' when 'orange' then interval '6 hours' when 'grapes' then interval '8 hours' when 'strawberry' then interval '10 hours' when 'watermelon' then interval '12 hours' else interval '100 years' end)*
  ((100-v_plot.telegram_reduction_percent)::numeric/100)::double precision);
 if v_ready>v_now then raise exception 'That crop is not ready for harvest yet.'; end if;
 if exists(select 1 from app_private.yarnhub_farm_harvest_sales s where s.plot_id=v_plot.id and s.crop_planted_at=v_plot.planted_at) then raise exception 'That crop has already been sold.'; end if;
 if exists(select 1 from app_private.yarnhub_farm_robberies r where r.plot_id=v_plot.id and r.crop_planted_at=v_plot.planted_at) then raise exception 'That harvest has already been stolen.'; end if;
 v_reward:=case v_plot.crop_key when 'chili' then 10000 when 'beet' then 1000 when 'pumpkin' then 1500 when 'pineapple' then 2000 when 'apple' then 4000 when 'orange' then 8000 when 'grapes' then 15000 when 'strawberry' then 30000 when 'watermelon' then 40000 else null end;
 if v_reward is null then raise exception 'This crop cannot be stolen.'; end if;
 insert into app_private.yarnhub_farm_robberies(robber_user_id,victim_user_id,farm_id,plot_id,crop_key,crop_planted_at,farm_points_stolen)
 values(v_uid,v_victim_farm.user_id,v_victim_farm.id,v_plot.id,v_plot.crop_key,v_plot.planted_at,v_reward);
 update public.yarnhub_farms set available_fp=available_fp+v_reward,lifetime_fp=lifetime_fp+v_reward,updated_at=v_now where id=v_own_farm.id;
 update public.yarnhub_farm_plots set plot_status='empty',crop_key=null,planted_at=null,growth_seconds=null,ready_at=null,
  growth_progress=0,growth_completed_at=null,harvest_ready_at=null,harvested_at=v_now,telegram_reduction_percent=0 where id=v_plot.id;
 return jsonb_build_object('success',true,'crop_key',v_plot.crop_key,'farm_points_stolen',v_reward,
  'message','You stole the '||v_plot.crop_key||' harvest and earned '||v_reward||' FP. The owner has lost that harvest.');
end $function$;

CREATE OR REPLACE FUNCTION public.yarnhub_submit_confession(p_body text, p_category text DEFAULT 'General'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid(); v_id uuid;
begin
 if v_user is null then raise exception 'Please sign in to submit a confession.'; end if;
 if char_length(btrim(coalesce(p_body,''))) < 8 or char_length(btrim(coalesce(p_body,''))) > 1200 then
  raise exception 'Your confession must be between 8 and 1,200 characters.';
 end if;
 if p_category not in ('General','Love & Relationships','Life','Funny','Advice') then
  raise exception 'Choose a valid category.';
 end if;
 if (select count(*) from app_private.yarnhub_confession_authors where author_user_id=v_user and created_at > now()-interval '24 hours') >= 3 then
  raise exception 'You have reached the limit of 3 confessions in 24 hours. Please try again later.';
 end if;
 insert into public.yarnhub_confessions(body,category) values(btrim(p_body),p_category) returning id into v_id;
 insert into app_private.yarnhub_confession_authors(confession_id,author_user_id) values(v_id,v_user);
 return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_submit_support_ticket(p_subject text, p_message text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid := auth.uid(); v_ticket uuid;
begin
 if v_uid is null then raise exception 'Please sign in to submit a support ticket.'; end if;
 if length(trim(coalesce(p_subject,''))) < 4 or length(trim(p_subject)) > 120 then raise exception 'Subject must be between 4 and 120 characters.'; end if;
 if length(trim(coalesce(p_message,''))) < 10 or length(trim(p_message)) > 5000 then raise exception 'Message must be between 10 and 5000 characters.'; end if;
 if exists(select 1 from public.yarnhub_support_tickets t where t.user_id=v_uid and t.status <> 'closed' and lower(t.subject)=lower(trim(p_subject)) and t.created_at > now()-interval '24 hours') then
   raise exception 'You already have an open ticket with this subject. Please continue that ticket instead.';
 end if;
 insert into public.yarnhub_support_tickets(user_id,subject) values(v_uid,trim(p_subject)) returning id into v_ticket;
 insert into public.yarnhub_support_replies(ticket_id,author_id,message,is_staff) values(v_ticket,v_uid,trim(p_message),false);
 return v_ticket;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_toggle_confession_reaction(p_confession_id uuid, p_reaction text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid(); v_existing text;
begin
 if v_user is null then raise exception 'Sign in to react.'; end if;
 if p_reaction not in ('heart','hug','relatable') then raise exception 'Invalid reaction.'; end if;
 if not exists (select 1 from public.yarnhub_confessions where id=p_confession_id and status='approved' and expires_at>now()) then raise exception 'This confession is no longer available.'; end if;
 select reaction into v_existing from public.yarnhub_confession_reactions where confession_id=p_confession_id and user_id=v_user;
 if v_existing=p_reaction then
  delete from public.yarnhub_confession_reactions where confession_id=p_confession_id and user_id=v_user;
  return null;
 end if;
 insert into public.yarnhub_confession_reactions(confession_id,user_id,reaction)
 values(p_confession_id,v_user,p_reaction)
 on conflict(confession_id,user_id) do update set reaction=excluded.reaction,created_at=now();
 return p_reaction;
end;
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_transfer_yc(p_recipient_username text, p_amount bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_sender uuid:=auth.uid(); v_recipient uuid;
 v_sender_wallet app_private.yarnhub_bonus_wallets%rowtype;
 v_recipient_wallet app_private.yarnhub_bonus_wallets%rowtype;
 v_transfer_id uuid; v_fee bigint; v_total bigint; v_min bigint; v_max bigint;
 v_fee_pct numeric; v_sender_rank smallint;
begin
 if v_sender is null then raise exception 'Sign in required'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Enter a valid transfer amount'; end if;
 select transfer_min_yc,transfer_max_yc,transfer_sender_fee_percent into v_min,v_max,v_fee_pct
 from app_private.yarnhub_economy_settings where id=1;
 if p_amount<v_min or p_amount>v_max then raise exception 'Transfers must be between % and % YC',v_min,v_max; end if;
 select current_rank into v_sender_rank from public.yarnhub_member_rank_progress where user_id=v_sender;
 if coalesce(v_sender_rank,0)<4 then raise exception 'YC transfers unlock at Rank 4'; end if;
 select id into v_recipient from public.profiles where lower(username)=lower(trim(p_recipient_username)) limit 1;
 if v_recipient is null then raise exception 'Recipient account not found'; end if;
 if v_recipient=v_sender then raise exception 'You cannot transfer YC to yourself'; end if;
 if v_recipient=(select id from public.profiles where username='system_1') then raise exception 'Transfers to the YarnHub System account are not allowed'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at)
 values(v_sender,0,now()),(v_recipient,0,now()) on conflict(user_id) do nothing;
 perform 1 from app_private.yarnhub_bonus_wallets where user_id=least(v_sender,v_recipient) for update;
 perform 1 from app_private.yarnhub_bonus_wallets where user_id=greatest(v_sender,v_recipient) for update;
 select * into v_sender_wallet from app_private.yarnhub_bonus_wallets where user_id=v_sender;
 select * into v_recipient_wallet from app_private.yarnhub_bonus_wallets where user_id=v_recipient;
 if v_sender_wallet.wallet_frozen then raise exception 'Your YC wallet is frozen: %',v_sender_wallet.freeze_reason; end if;
 if v_recipient_wallet.wallet_frozen then raise exception 'The recipient YC wallet cannot receive transfers right now'; end if;
 v_fee:=ceil(p_amount*v_fee_pct/100.0)::bigint; v_total:=p_amount+v_fee;
 if v_sender_wallet.balance<v_total then raise exception 'Insufficient YC. You need % YC including the % YC transfer fee',v_total,v_fee; end if;
 v_transfer_id:=gen_random_uuid();
 update app_private.yarnhub_bonus_wallets set balance=balance-v_total,updated_at=now()
 where user_id=v_sender returning * into v_sender_wallet;
 update app_private.yarnhub_bonus_wallets set balance=balance+p_amount,updated_at=now()
 where user_id=v_recipient returning * into v_recipient_wallet;
 insert into app_private.yarnhub_member_transfers(id,sender_id,recipient_id,currency,amount)
 values(v_transfer_id,v_sender,v_recipient,'yarnhub_coins',p_amount);
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,balance_after,reference_id,metadata)
 values
 (v_sender,'yarnhub_coins',-p_amount,'transfer_out','member transfer',v_transfer_id::text||'-out',v_sender_wallet.balance+v_fee,v_transfer_id,jsonb_build_object('recipient_id',v_recipient,'fee_yc',v_fee)),
 (v_sender,'yarnhub_coins',-v_fee,'transfer_fee','member transfer fee',v_transfer_id::text||'-fee',v_sender_wallet.balance,v_transfer_id,jsonb_build_object('recipient_id',v_recipient,'fee_percent',v_fee_pct)),
 (v_recipient,'yarnhub_coins',p_amount,'transfer_in','member transfer',v_transfer_id::text||'-in',v_recipient_wallet.balance,v_transfer_id,jsonb_build_object('sender_id',v_sender));
 return jsonb_build_object('success',true,'transfer_id',v_transfer_id,'amount_yc',p_amount,'fee_yc',v_fee,
 'total_debited_yc',v_total,'sender_balance_yc',v_sender_wallet.balance,'recipient_balance_yc',v_recipient_wallet.balance);
end;
$function$;

-- Revoke PostgreSQL's default PUBLIC EXECUTE and restore source role grants.
DO $revoke$ DECLARE r record; BEGIN FOR r IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public' AND p.proname = ANY(ARRAY['yarnhub_activate_profile_design','yarnhub_admin_award_profile_cosmetic','yarnhub_admin_bulk_award_profile_cosmetic','yarnhub_admin_create_community_goal','yarnhub_admin_revoke_profile_cosmetic','yarnhub_admin_set_immortal','yarnhub_apply_crop_boost','yarnhub_apply_sale_boost','yarnhub_before_user_created_ip_limit','yarnhub_buy_farm_animal','yarnhub_can_message_member','yarnhub_cancel_farm_telegram','yarnhub_care_for_animal','yarnhub_claim_bonus','yarnhub_claim_gold','yarnhub_close_support_ticket','yarnhub_club_announce','yarnhub_club_create','yarnhub_club_create_post','yarnhub_club_create_topic','yarnhub_club_join','yarnhub_club_kick_member','yarnhub_club_leave','yarnhub_club_like_topic','yarnhub_club_topic_allowance','yarnhub_collect_animal_product','yarnhub_confession_moderation_queue','yarnhub_confession_reaction_summary','yarnhub_convert_animal_products','yarnhub_convert_gc_to_yc','yarnhub_create_daily_question','yarnhub_delete_expired_confessions','yarnhub_enforce_moment_daily_limit','yarnhub_expire_daily_questions','yarnhub_expire_farm_telegrams','yarnhub_game_enter_room','yarnhub_get_active_profile_design','yarnhub_get_bonus_status','yarnhub_get_community_goal_data','yarnhub_get_farm_achievements','yarnhub_get_farm_leaderboard','yarnhub_get_farm_news','yarnhub_get_farm_telegram_target','yarnhub_get_gold_status','yarnhub_get_harvest_inventory','yarnhub_get_longest_online_ranking','yarnhub_get_member_day_leaderboard','yarnhub_get_member_day_page','yarnhub_get_member_friends','yarnhub_get_member_presence','yarnhub_get_member_profile','yarnhub_get_member_public_cards','yarnhub_get_member_rank_summary','yarnhub_get_member_status','yarnhub_get_member_vip_badge','yarnhub_get_my_animal_farm','yarnhub_get_my_chat_role','yarnhub_get_my_profile_interactions','yarnhub_get_my_vip_status','yarnhub_get_my_wallet_transactions','yarnhub_get_nickname_color','yarnhub_get_nickname_colors','yarnhub_get_plot_growth','yarnhub_get_premium_profile_locks','yarnhub_get_profile_interaction_counts','yarnhub_get_profile_view_count','yarnhub_get_profile_wallet_presence','yarnhub_get_robbery_targets','yarnhub_gift_vip','yarnhub_give_profile_love','yarnhub_guard_friend_request','yarnhub_guard_message_update','yarnhub_harvest_and_sell','yarnhub_harvest_crop','yarnhub_is_platform_owner','yarnhub_is_profile_cosmetics_admin','yarnhub_is_support_staff','yarnhub_jackmate_join','yarnhub_jackmate_pick','yarnhub_jackmate_settle','yarnhub_jackmate_state','yarnhub_like_profile','yarnhub_list_staff_members','yarnhub_list_vip_members','yarnhub_moment_cleanup_expired','yarnhub_my_wallet','yarnhub_my_wallet_history','yarnhub_notify_sender_telegram_accepted','yarnhub_owner_assign_staff','yarnhub_owner_economy_audit','yarnhub_owner_economy_find_members','yarnhub_owner_economy_leaderboard','yarnhub_owner_economy_overview','yarnhub_owner_economy_update_settings','yarnhub_owner_forum_autopost_status','yarnhub_owner_list_staff','yarnhub_owner_remove_staff','yarnhub_owner_run_forum_autopost','yarnhub_owner_set_forum_autopost_enabled','yarnhub_owner_set_wallet_freeze','yarnhub_pick_farm_telegram_member','yarnhub_plant_crop','yarnhub_publish_farm_news','yarnhub_purchase_vip','yarnhub_rank_heartbeat','yarnhub_record_goal_activity','yarnhub_reply_guestbook','yarnhub_reply_support_ticket','yarnhub_reset_profile_design','yarnhub_respond_farm_telegram','yarnhub_restore_profile_design','yarnhub_richest_members','yarnhub_rps_create_challenge','yarnhub_rps_make_move','yarnhub_rps_respond','yarnhub_rps_staff_reports','yarnhub_rps_state','yarnhub_rps_submit_report','yarnhub_run_birthday_automation','yarnhub_save_nickname_color','yarnhub_save_premium_profile_locks','yarnhub_save_profile_privacy','yarnhub_sell_farm_animal','yarnhub_sell_harvested_crop','yarnhub_send_farm_telegram','yarnhub_send_farm_telegram_to','yarnhub_send_member_currency','yarnhub_set_confession_expiry','yarnhub_set_member_activity','yarnhub_set_vip_auto_renew','yarnhub_shout_add_comment','yarnhub_shout_comment_list','yarnhub_shout_comment_report','yarnhub_shout_comment_toggle_like','yarnhub_shout_comments_feed','yarnhub_shout_count','yarnhub_shout_interactions','yarnhub_shout_likes_feed','yarnhub_shout_list','yarnhub_shout_list_with_points','yarnhub_shout_moderate','yarnhub_shout_moderation_list','yarnhub_shout_notification_read','yarnhub_shout_notifications_list','yarnhub_shout_publish','yarnhub_shout_report','yarnhub_shout_status','yarnhub_shout_tags_feed','yarnhub_shout_toggle_like','yarnhub_shout_toggle_repost','yarnhub_shout_top','yarnhub_shout_top_with_points','yarnhub_sign_guestbook','yarnhub_start_bonus_wait','yarnhub_start_plot_action','yarnhub_steal_farm_harvest','yarnhub_submit_confession','yarnhub_submit_support_ticket','yarnhub_toggle_confession_reaction','yarnhub_transfer_yc']) LOOP EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated',r.sig); END LOOP; END $revoke$;
GRANT EXECUTE ON FUNCTION public.yarnhub_activate_profile_design(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_admin_award_profile_cosmetic(uuid, text, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_admin_bulk_award_profile_cosmetic(uuid[], text, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_admin_create_community_goal(text, text, integer, timestamp with time zone, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_admin_revoke_profile_cosmetic(uuid, text, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_admin_set_immortal(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_apply_crop_boost(uuid, text, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_apply_sale_boost(uuid, text, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_buy_farm_animal(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_can_message_member(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_cancel_farm_telegram(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_care_for_animal(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_close_support_ticket(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_announce(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_create(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_create_post(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_create_topic(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_join(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_kick_member(uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_leave(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_like_topic(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_club_topic_allowance() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_collect_animal_product() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_confession_moderation_queue() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_confession_reaction_summary(uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_convert_animal_products(text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_convert_gc_to_yc(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_create_daily_question(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_expire_farm_telegrams() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_game_enter_room(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_active_profile_design(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_bonus_status(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_community_goal_data() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_farm_achievements(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_farm_leaderboard() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_farm_news() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_farm_telegram_target(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_harvest_inventory() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_longest_online_ranking() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_day_leaderboard() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_day_page(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_friends(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_presence(uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_profile(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_public_cards(uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_rank_summary(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_status(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_member_vip_badge(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_my_animal_farm() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_my_chat_role() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_my_profile_interactions() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_my_vip_status() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_my_wallet_transactions() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_nickname_color(text) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_nickname_color(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_nickname_colors(uuid[]) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_nickname_colors(uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_plot_growth(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_premium_profile_locks(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_profile_interaction_counts(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_profile_view_count(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_profile_wallet_presence(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_get_robbery_targets() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_gift_vip(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_give_profile_love(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_guard_friend_request() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_guard_friend_request() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_guard_message_update() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_guard_message_update() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_harvest_crop(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_is_platform_owner() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_is_profile_cosmetics_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_is_support_staff() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_jackmate_join(integer, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_jackmate_pick() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_jackmate_settle() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_jackmate_state() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_like_profile(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_list_staff_members() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_list_vip_members() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_my_wallet() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_my_wallet_history(integer, integer, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_notify_sender_telegram_accepted() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_notify_sender_telegram_accepted() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_assign_staff(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_economy_audit(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_economy_find_members(text, integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_economy_leaderboard() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_economy_overview() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_economy_update_settings(integer, integer, integer, integer, bigint, bigint, numeric, bigint, bigint, numeric, smallint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_forum_autopost_status() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_list_staff() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_remove_staff(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_run_forum_autopost() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_set_forum_autopost_enabled(boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_owner_set_wallet_freeze(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_pick_farm_telegram_member() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_plant_crop(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_publish_farm_news(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_purchase_vip(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_rank_heartbeat() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_record_goal_activity() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_record_goal_activity() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_reply_guestbook(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_reply_support_ticket(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_reset_profile_design() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_respond_farm_telegram(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_restore_profile_design(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_richest_members() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_richest_members() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_rps_create_challenge(uuid, integer, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_rps_make_move(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_rps_respond(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_rps_staff_reports() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_rps_state() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_rps_submit_report(uuid, text, text, text, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_save_nickname_color(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_save_premium_profile_locks(boolean, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_save_profile_privacy(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_sell_farm_animal() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_sell_harvested_crop(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_send_farm_telegram(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_send_member_currency(text, text, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_set_confession_expiry() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_set_confession_expiry() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_set_member_activity(text, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_set_vip_auto_renew(boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_add_comment(bigint, text, bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_comment_list(bigint) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_comment_list(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_comment_report(bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_comment_toggle_like(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_comments_feed(integer) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_comments_feed(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_count() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_count() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_interactions(bigint) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_interactions(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_likes_feed(integer) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_likes_feed(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_list(integer, integer) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_list(integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_list_with_points(integer, integer) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_list_with_points(integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_moderate(bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_moderation_list(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_notification_read(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_notifications_list(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_publish(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_report(bigint, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_status() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_tags_feed(integer) TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_tags_feed(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_toggle_like(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_toggle_repost(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_top() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_top() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_top_with_points() TO anon;
GRANT EXECUTE ON FUNCTION public.yarnhub_shout_top_with_points() TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_sign_guestbook(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_start_plot_action(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_steal_farm_harvest(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_submit_confession(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_submit_support_ticket(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_toggle_confession_reaction(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.yarnhub_transfer_yc(text, bigint) TO authenticated;
