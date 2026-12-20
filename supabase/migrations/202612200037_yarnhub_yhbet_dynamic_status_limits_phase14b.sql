-- YHbet Phase 14B follow-up: status RPC returns Owner-configured limits.
create or replace function public.yarnhub_yhbet_status()
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_settings app_private.yarnhub_economy_settings%rowtype;v_balance bigint;
begin
 if auth.uid() is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 select * into v_settings from app_private.yarnhub_economy_settings where id=1;
 select balance into v_balance from app_private.yarnhub_bonus_wallets where user_id=auth.uid();
 return jsonb_build_object(
  'enabled',coalesce(v_settings.football_arena_enabled,false) and not coalesce(v_settings.football_arena_private_test_only,true),
  'wallet_balance_yc',coalesce(v_balance,0),
  'min_stake_yc',v_settings.football_min_stake_yc,
  'max_stake_yc',v_settings.football_max_stake_yc,
  'max_payout_yc',v_settings.football_max_payout_yc,
  'max_selections',v_settings.football_max_accumulator_selections,
  'message',case when coalesce(v_settings.football_arena_enabled,false) and not coalesce(v_settings.football_arena_private_test_only,true)
   then 'YHbet is available.' else 'Bet placement is currently disabled while provider and launch checks are completed.' end);
end;$$;
revoke all on function public.yarnhub_yhbet_status() from public,anon;
grant execute on function public.yarnhub_yhbet_status() to authenticated;