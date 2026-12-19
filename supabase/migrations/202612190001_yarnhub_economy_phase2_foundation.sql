begin;

alter table app_private.yarnhub_bonus_wallets
  add column if not exists wallet_frozen boolean not null default false,
  add column if not exists freeze_reason text,
  add column if not exists frozen_at timestamptz,
  add column if not exists frozen_by uuid references auth.users(id) on delete set null;

alter table app_private.yarnhub_bonus_wallets
  drop constraint if exists yarnhub_bonus_wallets_freeze_reason_check;
alter table app_private.yarnhub_bonus_wallets
  add constraint yarnhub_bonus_wallets_freeze_reason_check
  check (wallet_frozen = false or nullif(btrim(freeze_reason), '') is not null);

alter table app_private.yarnhub_wallet_transactions
  add column if not exists balance_after bigint,
  add column if not exists reference_id uuid,
  add column if not exists metadata jsonb not null default '{}'::jsonb;

alter table app_private.yarnhub_wallet_transactions
  drop constraint if exists yarnhub_wallet_transactions_currency_check;
alter table app_private.yarnhub_wallet_transactions
  add constraint yarnhub_wallet_transactions_currency_check
  check (currency = any (array['credits'::text, 'yarnhub_coins'::text, 'gold_coins'::text]));

alter table app_private.yarnhub_member_transfers
  drop constraint if exists yarnhub_member_transfers_currency_check;
alter table app_private.yarnhub_member_transfers
  add constraint yarnhub_member_transfers_currency_check
  check (currency = any (array['credits'::text, 'yarnhub_coins'::text, 'gold_coins'::text]));

create table if not exists app_private.yarnhub_economy_settings (
  id smallint primary key default 1 check (id = 1),
  yc_label text not null default 'YarnHub Coins',
  yc_code text not null default 'YC',
  gc_label text not null default 'Gold Coins',
  gc_code text not null default 'GC',
  legacy_credit_to_yc_rate numeric(20,4) not null default 1 check (legacy_credit_to_yc_rate = 1),
  gc_to_yc_rate numeric(20,4) not null default 10 check (gc_to_yc_rate = 10),
  yc_to_gc_conversion_enabled boolean not null default false,
  member_gc_transfers_enabled boolean not null default false,
  yc_claim_amount integer not null default 200 check (yc_claim_amount > 0),
  yc_claim_interval_minutes integer not null default 30 check (yc_claim_interval_minutes > 0),
  yc_daily_claim_cap integer null check (yc_daily_claim_cap is null or yc_daily_claim_cap > 0),
  gc_claim_amount integer not null default 3 check (gc_claim_amount > 0),
  gc_claim_interval_minutes integer not null default 30 check (gc_claim_interval_minutes > 0),
  transfer_min_yc bigint not null default 100 check (transfer_min_yc > 0),
  transfer_max_yc bigint not null default 100000 check (transfer_max_yc >= transfer_min_yc),
  transfer_sender_fee_percent numeric(5,2) not null default 2.00 check (transfer_sender_fee_percent >= 0 and transfer_sender_fee_percent <= 100),
  football_min_stake_yc bigint not null default 100 check (football_min_stake_yc > 0),
  football_max_stake_yc bigint not null default 50000 check (football_max_stake_yc >= football_min_stake_yc),
  football_max_payout_yc numeric(24,0) not null default 200000000 check (football_max_payout_yc > 0),
  football_bookmaker_margin_percent numeric(5,2) not null default 5.00 check (football_bookmaker_margin_percent >= 0 and football_bookmaker_margin_percent < 100),
  football_max_accumulator_selections smallint not null default 30 check (football_max_accumulator_selections between 1 and 30),
  football_arena_enabled boolean not null default false,
  football_arena_private_test_only boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id) on delete set null
);

insert into app_private.yarnhub_economy_settings (id)
values (1)
on conflict (id) do nothing;

create table if not exists app_private.yarnhub_economy_migration_log (
  id bigserial primary key,
  migration_key text not null unique,
  description text not null,
  details jsonb not null default '{}'::jsonb,
  applied_at timestamptz not null default now()
);

create table if not exists app_private.yarnhub_economy_admin_audit (
  id bigserial primary key,
  actor_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_user_id uuid references auth.users(id) on delete set null,
  reason text,
  before_state jsonb not null default '{}'::jsonb,
  after_state jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists yarnhub_economy_admin_audit_created_at_idx
  on app_private.yarnhub_economy_admin_audit (created_at desc);
create index if not exists yarnhub_wallet_transactions_user_created_idx
  on app_private.yarnhub_wallet_transactions (user_id, created_at desc);
create index if not exists yarnhub_wallet_transactions_reference_idx
  on app_private.yarnhub_wallet_transactions (reference_id)
  where reference_id is not null;

create or replace function app_private.yarnhub_prevent_wallet_ledger_mutation()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  raise exception 'Wallet ledger entries are permanent; append a correcting transaction instead';
end;
$function$;

drop trigger if exists yarnhub_wallet_ledger_immutable on app_private.yarnhub_wallet_transactions;
create trigger yarnhub_wallet_ledger_immutable
before update or delete on app_private.yarnhub_wallet_transactions
for each row execute function app_private.yarnhub_prevent_wallet_ledger_mutation();

select cron.unschedule(jobid)
from cron.job
where jobname = 'yarnhub-wallet-history-cleanup';

insert into app_private.yarnhub_economy_migration_log (migration_key, description, details)
values (
  'phase_2_economy_foundation_v1',
  'Added YC/GC economy settings, wallet freeze metadata, immutable ledger support and disabled short-retention cleanup.',
  jsonb_build_object(
    'balances_changed', false,
    'credit_to_yc_rate', 1,
    'gc_to_yc_rate', 10,
    'transfer_min_yc', 100,
    'transfer_max_yc', 100000,
    'transfer_sender_fee_percent', 2,
    'football_arena_enabled', false,
    'football_arena_private_test_only', true
  )
)
on conflict (migration_key) do nothing;

revoke all on app_private.yarnhub_economy_settings from anon, authenticated;
revoke all on app_private.yarnhub_economy_migration_log from anon, authenticated;
revoke all on app_private.yarnhub_economy_admin_audit from anon, authenticated;

commit;
