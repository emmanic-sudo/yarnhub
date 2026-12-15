-- Serialize profile-design lifecycle operations so simultaneous activation,
-- reset and recovery calls cannot overwrite each other's snapshots.
-- Also make repeated activation/reset idempotent to avoid empty backup rows.

create or replace function public.yarnhub_activate_profile_design(p_design_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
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
 if v_new_config ? 'background_preset' and coalesce(v_new_config->>'background_preset','') not in ('emerald','royal_gold','forest','midnight') then raise exception 'Invalid background preset.'; end if;

 v_asset_id:=nullif(v_new_config->>'background_asset_id','')::uuid;
 if v_asset_id is not null and not exists(select 1 from public.profile_customization_assets a where a.id=v_asset_id and a.user_id=v_uid and a.asset_type='background') then raise exception 'The selected background upload does not belong to this member.'; end if;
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

create or replace function public.yarnhub_reset_profile_design()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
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

revoke all on function public.yarnhub_activate_profile_design(uuid) from public, anon;
grant execute on function public.yarnhub_activate_profile_design(uuid) to authenticated;
revoke all on function public.yarnhub_reset_profile_design() from public, anon;
grant execute on function public.yarnhub_reset_profile_design() to authenticated;
