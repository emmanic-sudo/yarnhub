
create table if not exists app_private.yarnhub_shouts (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  content text not null check (char_length(btrim(content)) between 1 and 280),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '7 days')
);
create index if not exists yarnhub_shouts_expiry_idx on app_private.yarnhub_shouts (expires_at);
create index if not exists yarnhub_shouts_recent_idx on app_private.yarnhub_shouts (created_at desc);
create table if not exists app_private.yarnhub_shout_daily_usage (
  user_id uuid not null references auth.users(id) on delete cascade,
  local_date date not null,
  published_count integer not null default 0 check (published_count >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, local_date)
);
alter table app_private.yarnhub_shouts enable row level security;
alter table app_private.yarnhub_shout_daily_usage enable row level security;
revoke all on app_private.yarnhub_shouts from anon, authenticated;
revoke all on app_private.yarnhub_shout_daily_usage from anon, authenticated;

create or replace function public.yarnhub_shout_status()
returns table (credits_balance integer, discounted_shouts_used integer, discounted_shouts_remaining integer, next_shout_cost integer, reset_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_today date := (now() at time zone 'Africa/Lagos')::date;
  v_used integer := 0;
  v_balance integer := 0;
begin
  if v_user_id is null then raise exception 'Sign in to check your Shout balance'; end if;
  insert into app_private.yarnhub_bonus_wallets(user_id,balance) values(v_user_id,0) on conflict(user_id) do nothing;
  select w.balance into v_balance from app_private.yarnhub_bonus_wallets w where w.user_id=v_user_id;
  select coalesce(u.published_count,0) into v_used from app_private.yarnhub_shout_daily_usage u where u.user_id=v_user_id and u.local_date=v_today;
  v_used := least(coalesce(v_used,0),5);
  return query select coalesce(v_balance,0),v_used,greatest(0,5-v_used),case when v_used<5 then 200 else 10000 end,((v_today+1)::timestamp at time zone 'Africa/Lagos');
end;
$function$;

create or replace function public.yarnhub_shout_publish(p_content text)
returns table (shout_id bigint, credits_balance integer, charged_credits integer, discounted_shouts_used integer, discounted_shouts_remaining integer)
language plpgsql security definer set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_today date := (now() at time zone 'Africa/Lagos')::date;
  v_content text := btrim(coalesce(p_content,''));
  v_used integer := 0;
  v_cost integer;
  v_balance integer;
  v_shout_id bigint;
begin
  if v_user_id is null then raise exception 'Sign in to publish a Shout'; end if;
  if char_length(v_content)<1 or char_length(v_content)>280 then raise exception 'A Shout must contain between 1 and 280 characters'; end if;
  insert into app_private.yarnhub_bonus_wallets(user_id,balance) values(v_user_id,0) on conflict(user_id) do nothing;
  select w.balance into v_balance from app_private.yarnhub_bonus_wallets w where w.user_id=v_user_id for update;
  insert into app_private.yarnhub_shout_daily_usage(user_id,local_date,published_count) values(v_user_id,v_today,0) on conflict(user_id,local_date) do nothing;
  select u.published_count into v_used from app_private.yarnhub_shout_daily_usage u where u.user_id=v_user_id and u.local_date=v_today for update;
  v_cost := case when v_used<5 then 200 else 10000 end;
  if coalesce(v_balance,0)<v_cost then raise exception 'Not enough Credits. This Shout costs % Credits; your balance is %.',v_cost,coalesce(v_balance,0); end if;
  update app_private.yarnhub_bonus_wallets w set balance=w.balance-v_cost,updated_at=now()
    where w.user_id=v_user_id and w.balance>=v_cost returning w.balance into v_balance;
  if v_balance is null then raise exception 'Your Credits balance changed. Please try again.'; end if;
  insert into app_private.yarnhub_shouts(user_id,content) values(v_user_id,v_content) returning id into v_shout_id;
  update app_private.yarnhub_shout_daily_usage u set published_count=u.published_count+1,updated_at=now()
    where u.user_id=v_user_id and u.local_date=v_today returning u.published_count into v_used;
  insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
    values(v_user_id,'credits',-v_cost,'shout','YarnHub Shout','shout-'||v_shout_id::text);
  return query select v_shout_id,v_balance,v_cost,least(v_used,5),greatest(0,5-v_used);
end;
$function$;

create or replace function public.yarnhub_shout_list(p_limit integer default 4,p_offset integer default 0)
returns table (id bigint,user_id uuid,username text,display_name text,avatar_url text,content text,created_at timestamptz,expires_at timestamptz)
language plpgsql security definer set search_path = ''
as $function$
begin
  delete from app_private.yarnhub_shouts s where s.expires_at<=now();
  return query
  select s.id,s.user_id,p.username,p.display_name,p.avatar_url,s.content,s.created_at,s.expires_at
  from app_private.yarnhub_shouts s join public.profiles p on p.id=s.user_id
  where s.expires_at>now()
  order by s.created_at desc,s.id desc
  limit greatest(1,least(coalesce(p_limit,4),50)) offset greatest(coalesce(p_offset,0),0);
end;
$function$;

revoke all on function public.yarnhub_shout_status() from public;
revoke all on function public.yarnhub_shout_publish(text) from public;
revoke all on function public.yarnhub_shout_list(integer,integer) from public;
grant execute on function public.yarnhub_shout_status() to authenticated;
grant execute on function public.yarnhub_shout_publish(text) to authenticated;
grant execute on function public.yarnhub_shout_list(integer,integer) to anon,authenticated;

do $$
declare v_job_id bigint;
begin
  select jobid into v_job_id from cron.job where jobname='yarnhub-shout-expiry';
  if v_job_id is not null then perform cron.unschedule(v_job_id); end if;
  perform cron.schedule('yarnhub-shout-expiry','0 23 * * *',
    'delete from app_private.yarnhub_shouts where expires_at <= now(); delete from app_private.yarnhub_shout_daily_usage where local_date < (now() at time zone ''Africa/Lagos'')::date - 35;');
end;
$$;
