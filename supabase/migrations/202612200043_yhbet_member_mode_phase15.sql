-- YHbet is no longer flagged as private test-only. Public betting remains independently disabled.
do $$
declare v_owner uuid;v_before boolean;v_enabled boolean;
begin
 select owner_user_id into v_owner from app_private.yarnhub_football_provider_cron_config where id=true;
 select football_arena_private_test_only,football_arena_enabled into v_before,v_enabled
 from app_private.yarnhub_economy_settings where id=1;
 if v_before then
  update app_private.yarnhub_economy_settings set football_arena_private_test_only=false where id=1;
  insert into app_private.yarnhub_economy_admin_audit(actor_id,action,reason,before_state,after_state)
  values(v_owner,'yhbet_test_mode_disabled','YHbet is now member-facing; betting remains disabled pending launch checks.',
   jsonb_build_object('football_arena_private_test_only',v_before,'football_arena_enabled',v_enabled),
   jsonb_build_object('football_arena_private_test_only',false,'football_arena_enabled',v_enabled));
 end if;
end $$;
