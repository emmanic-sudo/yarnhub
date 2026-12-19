begin;
create or replace function app_private.yarnhub_guard_frozen_yc_debit()
returns trigger language plpgsql set search_path=''
as $function$
begin
 if new.balance<old.balance and old.wallet_frozen then
  raise exception 'This YarnHub Coins wallet is frozen; YC spending and transfers are disabled';
 end if;
 return new;
end;$function$;
drop trigger if exists yarnhub_frozen_yc_debit_guard on app_private.yarnhub_bonus_wallets;
create trigger yarnhub_frozen_yc_debit_guard before update of balance on app_private.yarnhub_bonus_wallets for each row execute function app_private.yarnhub_guard_frozen_yc_debit();

create or replace function app_private.yarnhub_prevent_economy_audit_mutation()
returns trigger language plpgsql set search_path=''
as $function$
begin
 raise exception 'Economy administration audit records are append-only';
end;$function$;
drop trigger if exists yarnhub_economy_admin_audit_immutable on app_private.yarnhub_economy_admin_audit;
create trigger yarnhub_economy_admin_audit_immutable before update or delete on app_private.yarnhub_economy_admin_audit for each row execute function app_private.yarnhub_prevent_economy_audit_mutation();
commit;