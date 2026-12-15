-- Enforce the five-design maximum in the database and make recovery restore
-- reuse an existing saved-design slot when the original design still exists.

create or replace function app_private.yarnhub_enforce_profile_design_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_count integer;
begin
  if new.user_id is null then
    raise exception 'A design owner is required.';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 918273));

  if not app_private.yarnhub_has_active_profile_premium(new.user_id) then
    raise exception 'An active CL Premium membership is required.' using errcode='insufficient_privilege';
  end if;

  if tg_op = 'UPDATE' then
    select count(*) into v_count
    from public.profile_customization_designs
    where user_id = new.user_id and id <> old.id;
  else
    select count(*) into v_count
    from public.profile_customization_designs
    where user_id = new.user_id;
  end if;

  if v_count >= 5 then
    raise exception 'You can save a maximum of five profile designs. Delete an unused draft first.';
  end if;

  return new;
end;
$function$;

revoke all on function app_private.yarnhub_enforce_profile_design_limit() from public, anon, authenticated;

-- The existing trigger covers INSERT and changes to user_id. Replace its
-- function implementation above; do not install a duplicate trigger.
drop trigger if exists yarnhub_profile_design_limit_before_insert on public.profile_customization_designs;

create or replace function public.yarnhub_restore_profile_design(p_recovery_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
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

  -- Always preserve the current appearance before restoring an older snapshot.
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
      -- Reuse the original saved-design slot rather than creating a duplicate.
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

revoke all on function public.yarnhub_restore_profile_design(uuid) from public, anon;
grant execute on function public.yarnhub_restore_profile_design(uuid) to authenticated;
