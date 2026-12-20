-- YarnHub Farm Stage 1: Database and security foundation
-- Applied to Supabase project ylikssojlqsbgrglcrdr via migration
-- yarnhub_farm_stage1_database_foundation.
-- Additive only: no existing farm, plot, harvest, animal, or wallet rows were deleted
-- or rewritten.

create table if not exists public.yarnhub_farm_crop_catalog (
  crop_key text primary key,
  crop_name text not null,
  icon text not null,
  unlock_level integer not null check (unlock_level >= 1),
  growth_seconds integer not null check (growth_seconds > 0),
  harvest_reward_fp bigint not null check (harvest_reward_fp >= 0),
  sort_order integer not null,
  active boolean not null default true,
  updated_at timestamptz not null default pg_catalog.now(),
  constraint yarnhub_farm_crop_catalog_key_check
    check (crop_key in ('chili','beet','pumpkin','pineapple','apple','orange','grapes','strawberry','watermelon'))
);

insert into public.yarnhub_farm_crop_catalog
  (crop_key,crop_name,icon,unlock_level,growth_seconds,harvest_reward_fp,sort_order,active)
values
  ('chili','Chili','🌶️',1,14400,10000,1,true),
  ('beet','Beet','🫜',3,28800,1000,2,true),
  ('pumpkin','Pumpkin','🎃',15,43200,1500,3,true),
  ('pineapple','Pineapple','🍍',30,86400,2000,4,true),
  ('apple','Apple','🍎',60,129600,4000,5,true),
  ('orange','Orange','🍊',100,172800,8000,6,true),
  ('grapes','Grapes','🍇',200,259200,15000,7,true),
  ('strawberry','Strawberry','🍓',500,345600,30000,8,true),
  ('watermelon','Watermelon','🍉',1000,432000,40000,9,true)
on conflict (crop_key) do update set
  crop_name=excluded.crop_name, icon=excluded.icon, unlock_level=excluded.unlock_level,
  growth_seconds=excluded.growth_seconds, harvest_reward_fp=excluded.harvest_reward_fp,
  sort_order=excluded.sort_order, active=excluded.active, updated_at=pg_catalog.now();

alter table public.yarnhub_farm_crop_catalog enable row level security;
drop policy if exists "Authenticated members can read active farm crops" on public.yarnhub_farm_crop_catalog;
create policy "Authenticated members can read active farm crops"
  on public.yarnhub_farm_crop_catalog for select to authenticated using (active = true);
revoke all on table public.yarnhub_farm_crop_catalog from anon, authenticated;
grant select on table public.yarnhub_farm_crop_catalog to authenticated;

create table if not exists app_private.yarnhub_farm_crop_unlocks (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.yarnhub_farms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  crop_key text not null references public.yarnhub_farm_crop_catalog(crop_key),
  unlocked_at timestamptz not null default pg_catalog.now(),
  unlocked_at_level integer not null check (unlocked_at_level >= 1),
  unlock_source text not null default 'farm_level'
    check (unlock_source in ('farm_level','migration','admin')),
  unique (farm_id,crop_key)
);
create index if not exists yarnhub_farm_crop_unlocks_user_idx
  on app_private.yarnhub_farm_crop_unlocks(user_id,unlocked_at desc);
alter table app_private.yarnhub_farm_crop_unlocks enable row level security;
revoke all on table app_private.yarnhub_farm_crop_unlocks from public, anon, authenticated;
grant all on table app_private.yarnhub_farm_crop_unlocks to service_role;

create table if not exists app_private.yarnhub_farm_harvest_inventory (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.yarnhub_farms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  source_plot_id uuid references public.yarnhub_farm_plots(id) on delete set null,
  crop_key text not null references public.yarnhub_farm_crop_catalog(crop_key),
  crop_planted_at timestamptz not null,
  harvested_at timestamptz not null default pg_catalog.now(),
  sell_available_at timestamptz not null,
  reward_fp bigint not null check (reward_fp > 0),
  sold_at timestamptz,
  created_at timestamptz not null default pg_catalog.now(),
  constraint yarnhub_farm_inventory_sell_time_check
    check (sell_available_at >= harvested_at + interval '4 hours'),
  constraint yarnhub_farm_inventory_sold_time_check
    check (sold_at is null or sold_at >= sell_available_at),
  unique (source_plot_id,crop_planted_at)
);
create index if not exists yarnhub_farm_inventory_user_pending_idx
  on app_private.yarnhub_farm_harvest_inventory(user_id,sell_available_at) where sold_at is null;
create index if not exists yarnhub_farm_inventory_farm_created_idx
  on app_private.yarnhub_farm_harvest_inventory(farm_id,created_at desc);
alter table app_private.yarnhub_farm_harvest_inventory enable row level security;
revoke all on table app_private.yarnhub_farm_harvest_inventory from public, anon, authenticated;
grant all on table app_private.yarnhub_farm_harvest_inventory to service_role;

create table if not exists app_private.yarnhub_farm_boost_transactions (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.yarnhub_farms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  plot_id uuid references public.yarnhub_farm_plots(id) on delete set null,
  crop_key text not null references public.yarnhub_farm_crop_catalog(crop_key),
  boost_type text not null check (boost_type in ('quick','super','instant')),
  timer_type text not null check (timer_type in ('growth','sale_wait')),
  fp_cost bigint not null check (fp_cost > 0),
  seconds_removed integer not null check (seconds_removed > 0),
  remaining_seconds_before integer not null check (remaining_seconds_before > 0),
  created_at timestamptz not null default pg_catalog.now(),
  idempotency_key uuid not null,
  unique (user_id,idempotency_key)
);
create index if not exists yarnhub_farm_boost_transactions_user_idx
  on app_private.yarnhub_farm_boost_transactions(user_id,created_at desc);
alter table app_private.yarnhub_farm_boost_transactions enable row level security;
revoke all on table app_private.yarnhub_farm_boost_transactions from public, anon, authenticated;
grant all on table app_private.yarnhub_farm_boost_transactions to service_role;

create or replace function app_private.yarnhub_sync_permanent_crop_unlocks()
returns trigger language plpgsql security definer set search_path = ''
as $function$
begin
  insert into app_private.yarnhub_farm_crop_unlocks
    (farm_id,user_id,crop_key,unlocked_at_level,unlock_source)
  select new.id,new.user_id,c.crop_key,new.level,'farm_level'
  from public.yarnhub_farm_crop_catalog c
  where c.active = true and c.unlock_level <= new.level
  on conflict (farm_id,crop_key) do nothing;
  return new;
end;
$function$;
revoke all on function app_private.yarnhub_sync_permanent_crop_unlocks() from public, anon, authenticated;

drop trigger if exists yarnhub_sync_permanent_crop_unlocks on public.yarnhub_farms;
create trigger yarnhub_sync_permanent_crop_unlocks
after insert or update of level on public.yarnhub_farms
for each row execute function app_private.yarnhub_sync_permanent_crop_unlocks();

insert into app_private.yarnhub_farm_crop_unlocks
  (farm_id,user_id,crop_key,unlocked_at_level,unlock_source)
select f.id,f.user_id,c.crop_key,f.level,'migration'
from public.yarnhub_farms f cross join public.yarnhub_farm_crop_catalog c
where c.active = true and c.unlock_level <= f.level
on conflict (farm_id,crop_key) do nothing;
