create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table public.yarnhub_farms (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  farm_name text not null,
  level integer not null default 1 check (level >= 1),
  available_fp bigint not null default 0 check (available_fp >= 0),
  lifetime_fp bigint not null default 0 check (lifetime_fp >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint yarnhub_farms_name_length check (char_length(btrim(farm_name)) between 3 and 24)
);
create unique index yarnhub_farms_name_lower_uidx on public.yarnhub_farms (lower(farm_name));

create table public.yarnhub_farm_plots (
  id uuid primary key default gen_random_uuid(),
  farm_id uuid not null references public.yarnhub_farms(id) on delete cascade,
  plot_number smallint not null check (plot_number between 1 and 3),
  plot_status text not null default 'empty' check (plot_status in ('empty','planted','growing','mature')),
  created_at timestamptz not null default now(),
  unique (farm_id, plot_number)
);

alter table public.yarnhub_farms enable row level security;
alter table public.yarnhub_farm_plots enable row level security;

create policy "Members can view their own farm"
on public.yarnhub_farms for select to authenticated
using ((select auth.uid()) = user_id);

create policy "Members can create their own farm"
on public.yarnhub_farms for insert to authenticated
with check ((select auth.uid()) = user_id);

create policy "Members can view their own farm plots"
on public.yarnhub_farm_plots for select to authenticated
using (exists (
  select 1 from public.yarnhub_farms f
  where f.id = yarnhub_farm_plots.farm_id
    and f.user_id = (select auth.uid())
));

revoke all on public.yarnhub_farms from anon, authenticated;
revoke all on public.yarnhub_farm_plots from anon, authenticated;
grant select on public.yarnhub_farms to authenticated;
grant insert (user_id, farm_name) on public.yarnhub_farms to authenticated;
grant select on public.yarnhub_farm_plots to authenticated;

create or replace function private.yarnhub_create_three_farm_plots()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.yarnhub_farm_plots (farm_id, plot_number)
  values (new.id, 1), (new.id, 2), (new.id, 3);
  return new;
end;
$$;
revoke all on function private.yarnhub_create_three_farm_plots() from public, anon, authenticated;

create trigger yarnhub_farm_create_starter_plots
after insert on public.yarnhub_farms
for each row execute function private.yarnhub_create_three_farm_plots();

grant usage on schema public to authenticated;
