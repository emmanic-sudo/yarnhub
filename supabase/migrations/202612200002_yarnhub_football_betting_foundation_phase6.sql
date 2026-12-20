begin;

create table if not exists app_private.yarnhub_football_test_wallets (
  id uuid primary key default gen_random_uuid(),
  wallet_name text not null,
  balance_yc bigint not null default 0 check (balance_yc >= 0),
  is_active boolean not null default true,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (char_length(btrim(wallet_name)) between 2 and 60)
);
create unique index if not exists yarnhub_football_test_wallets_name_uq on app_private.yarnhub_football_test_wallets (lower(wallet_name));

create table if not exists app_private.yarnhub_football_test_wallet_ledger (
  id bigint generated always as identity primary key,
  wallet_id uuid not null references app_private.yarnhub_football_test_wallets(id),
  amount_yc bigint not null check (amount_yc <> 0),
  balance_after_yc bigint not null check (balance_after_yc >= 0),
  entry_type text not null check (entry_type in ('owner_funding','bet_stake','bet_return','cash_out','owner_adjustment','void_refund')),
  reference_id uuid,
  idempotency_key text not null,
  note text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  unique(wallet_id,idempotency_key)
);
create index if not exists yarnhub_football_test_ledger_wallet_created_idx on app_private.yarnhub_football_test_wallet_ledger(wallet_id,created_at desc);

create table if not exists app_private.yarnhub_football_markets (
  id uuid primary key default gen_random_uuid(),
  fixture_id uuid not null references app_private.yarnhub_football_fixtures(id),
  market_code text not null references app_private.yarnhub_football_market_catalog(market_code),
  market_label text not null,
  market_line text,
  provider_market_id text,
  status text not null default 'draft' check(status in ('draft','open','suspended','closed')),
  provider_verified boolean not null default false,
  created_by uuid references auth.users(id),
  updated_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists yarnhub_football_markets_fixture_status_idx on app_private.yarnhub_football_markets(fixture_id,status);

create table if not exists app_private.yarnhub_football_market_selections (
  id uuid primary key default gen_random_uuid(),
  market_id uuid not null references app_private.yarnhub_football_markets(id),
  selection_key text not null,
  selection_label text not null,
  provider_selection_id text,
  provider_decimal_odds numeric(12,4),
  offered_decimal_odds numeric(12,4),
  is_active boolean not null default true,
  updated_at timestamptz not null default now(),
  check(provider_decimal_odds is null or provider_decimal_odds > 1),
  check(offered_decimal_odds is null or offered_decimal_odds > 1),
  unique(market_id,selection_key)
);
create index if not exists yarnhub_football_selections_market_active_idx on app_private.yarnhub_football_market_selections(market_id,is_active);

create table if not exists app_private.yarnhub_football_test_bets (
  id uuid primary key default gen_random_uuid(),
  wallet_id uuid not null references app_private.yarnhub_football_test_wallets(id),
  bet_reference text not null unique,
  bet_type text not null check(bet_type in ('single','accumulator','bet_builder')),
  stake_yc bigint not null check(stake_yc between 100 and 50000),
  total_odds numeric(20,6) not null check(total_odds > 1),
  potential_return_yc numeric(24,0) not null check(potential_return_yc > 0 and potential_return_yc <= 200000000),
  status text not null default 'open' check(status in ('open','won','lost','cashed_out','void','cancelled')),
  idempotency_key text not null,
  placed_at timestamptz not null default now(),
  settled_at timestamptz,
  payout_yc bigint not null default 0 check(payout_yc >= 0),
  created_by uuid not null references auth.users(id),
  unique(wallet_id,idempotency_key)
);
create index if not exists yarnhub_football_test_bets_wallet_placed_idx on app_private.yarnhub_football_test_bets(wallet_id,placed_at desc);
create index if not exists yarnhub_football_test_bets_status_idx on app_private.yarnhub_football_test_bets(status,placed_at desc);

create table if not exists app_private.yarnhub_football_test_bet_legs (
  id bigint generated always as identity primary key,
  bet_id uuid not null references app_private.yarnhub_football_test_bets(id),
  fixture_id uuid not null references app_private.yarnhub_football_fixtures(id),
  market_id uuid not null references app_private.yarnhub_football_markets(id),
  selection_id uuid not null references app_private.yarnhub_football_market_selections(id),
  selection_label_snapshot text not null,
  market_label_snapshot text not null,
  fixture_label_snapshot text not null,
  odds_snapshot numeric(12,4) not null check(odds_snapshot > 1),
  created_at timestamptz not null default now()
);
create index if not exists yarnhub_football_test_bet_legs_bet_idx on app_private.yarnhub_football_test_bet_legs(bet_id);

create table if not exists app_private.yarnhub_football_test_bet_audit (
  id bigint generated always as identity primary key,
  bet_id uuid references app_private.yarnhub_football_test_bets(id),
  wallet_id uuid references app_private.yarnhub_football_test_wallets(id),
  action text not null,
  reason text,
  before_state jsonb not null default '{}'::jsonb,
  after_state jsonb not null default '{}'::jsonb,
  actor_id uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create index if not exists yarnhub_football_test_bet_audit_created_idx on app_private.yarnhub_football_test_bet_audit(created_at desc);

create or replace function app_private.yarnhub_prevent_football_test_ledger_mutation()
returns trigger language plpgsql set search_path='' as $function$
begin
  raise exception 'Football test wallet ledger is permanent; append a correcting entry instead';
end;
$function$;
drop trigger if exists yarnhub_football_test_ledger_immutable on app_private.yarnhub_football_test_wallet_ledger;
create trigger yarnhub_football_test_ledger_immutable before update or delete on app_private.yarnhub_football_test_wallet_ledger for each row execute function app_private.yarnhub_prevent_football_test_ledger_mutation();

create or replace function app_private.yarnhub_prevent_football_test_audit_mutation()
returns trigger language plpgsql set search_path='' as $function$
begin
  raise exception 'Football test audit records are permanent';
end;
$function$;
drop trigger if exists yarnhub_football_test_audit_immutable on app_private.yarnhub_football_test_bet_audit;
create trigger yarnhub_football_test_audit_immutable before update or delete on app_private.yarnhub_football_test_bet_audit for each row execute function app_private.yarnhub_prevent_football_test_audit_mutation();

alter table app_private.yarnhub_football_test_wallets enable row level security;
alter table app_private.yarnhub_football_test_wallet_ledger enable row level security;
alter table app_private.yarnhub_football_markets enable row level security;
alter table app_private.yarnhub_football_market_selections enable row level security;
alter table app_private.yarnhub_football_test_bets enable row level security;
alter table app_private.yarnhub_football_test_bet_legs enable row level security;
alter table app_private.yarnhub_football_test_bet_audit enable row level security;

revoke all on app_private.yarnhub_football_test_wallets,app_private.yarnhub_football_test_wallet_ledger,app_private.yarnhub_football_markets,app_private.yarnhub_football_market_selections,app_private.yarnhub_football_test_bets,app_private.yarnhub_football_test_bet_legs,app_private.yarnhub_football_test_bet_audit from public,anon,authenticated;

insert into app_private.yarnhub_economy_migration_log(migration_key,description,details)
values('phase_6_betting_foundation_v1','Created isolated Football Arena test wallets, immutable test ledger, market/selection odds storage, test bet slips, legs and audit records.',jsonb_build_object('real_member_wallets_accessed',false,'test_wallets_auto_funded',false,'test_wallet_funding','Owner-issued only','bet_types',jsonb_build_array('single','accumulator','bet_builder'),'max_selections',30,'min_stake_yc',100,'max_stake_yc',50000,'max_payout_yc',200000000,'public_betting_enabled',false))
on conflict(migration_key) do nothing;

commit;