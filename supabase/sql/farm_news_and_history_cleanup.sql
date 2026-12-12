-- YarnHub Farm News and seven-day temporary activity cleanup.
-- Each news post expires 24 hours after its own publication timestamp.
-- Financial and security ledgers are intentionally retained.

create table if not exists public.yarnhub_farm_news (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 5 and 100),
  body text not null check (char_length(body) between 10 and 2500),
  category text not null default 'announcement' check (category in ('announcement','update','warning','event')),
  author_user_id uuid not null references auth.users(id) on delete restrict,
  author_name text not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  constraint yarnhub_farm_news_expiry_window check (expires_at > created_at and expires_at <= created_at + interval '24 hours 1 minute')
);
create index if not exists yarnhub_farm_news_active_idx on public.yarnhub_farm_news (expires_at desc, created_at desc);
alter table public.yarnhub_farm_news enable row level security;
revoke all on public.yarnhub_farm_news from anon, authenticated;
grant select on public.yarnhub_farm_news to authenticated;
drop policy if exists yarnhub_farm_news_read_active on public.yarnhub_farm_news;
create policy yarnhub_farm_news_read_active on public.yarnhub_farm_news for select to authenticated using (expires_at > now());

create or replace function public.yarnhub_get_farm_news()
returns table(id uuid,title text,body text,category text,author_name text,created_at timestamptz,expires_at timestamptz)
language sql stable security invoker set search_path = ''
as $$
  select n.id,n.title,n.body,n.category,n.author_name,n.created_at,n.expires_at
  from public.yarnhub_farm_news n
  where n.expires_at > now()
  order by n.created_at desc
  limit 100;
$$;
revoke all on function public.yarnhub_get_farm_news() from public, anon;
grant execute on function public.yarnhub_get_farm_news() to authenticated;

create or replace function public.yarnhub_publish_farm_news(p_title text,p_body text,p_category text default 'announcement')
returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_author text;
  v_row public.yarnhub_farm_news%rowtype;
begin
  if v_uid is null then raise exception 'Please sign in to publish farm news.'; end if;
  v_role := public.yarnhub_get_my_chat_role();
  if coalesce(v_role,'member') not in ('owner','admin') then raise exception 'Only YarnHub administrators can publish Farm News.'; end if;
  if char_length(trim(coalesce(p_title,''))) not between 5 and 100 then raise exception 'Title must be between 5 and 100 characters.'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 10 and 2500 then raise exception 'News must be between 10 and 2,500 characters.'; end if;
  if coalesce(p_category,'announcement') not in ('announcement','update','warning','event') then raise exception 'Choose a valid news category.'; end if;
  select coalesce(nullif(trim(display_name),''),nullif(trim(username),''),'YarnHub Admin')
    into v_author from public.profiles where id=v_uid;
  insert into public.yarnhub_farm_news(title,body,category,author_user_id,author_name,created_at,expires_at)
  values(trim(p_title),trim(p_body),coalesce(p_category,'announcement'),v_uid,coalesce(v_author,'YarnHub Admin'),now(),now()+interval '24 hours')
  returning * into v_row;
  return jsonb_build_object('id',v_row.id,'title',v_row.title,'created_at',v_row.created_at,'expires_at',v_row.expires_at,'message','Farm News published. It will expire automatically after 24 hours.');
end;
$$;
revoke all on function public.yarnhub_publish_farm_news(text,text,text) from public, anon;
grant execute on function public.yarnhub_publish_farm_news(text,text,text) to authenticated;

create or replace function app_private.yarnhub_cleanup_farm_news_and_history()
returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_news integer := 0;
  v_actions integer := 0;
  v_telegrams integer := 0;
begin
  delete from public.yarnhub_farm_news where expires_at <= now();
  get diagnostics v_news = row_count;
  delete from public.yarnhub_farm_plot_actions where created_at < now() - interval '7 days';
  get diagnostics v_actions = row_count;
  delete from public.yarnhub_farm_telegrams where created_at < now() - interval '7 days' and status <> 'pending';
  get diagnostics v_telegrams = row_count;
  return jsonb_build_object('expired_news_removed',v_news,'old_plot_activity_removed',v_actions,'old_completed_telegrams_removed',v_telegrams);
end;
$$;
revoke all on function app_private.yarnhub_cleanup_farm_news_and_history() from public, anon, authenticated;

do $$
declare v_job_id bigint;
begin
  select jobid into v_job_id from cron.job where jobname='yarnhub-farm-news-and-history-cleanup' limit 1;
  if v_job_id is not null then perform cron.unschedule(v_job_id); end if;
  perform cron.schedule('yarnhub-farm-news-and-history-cleanup','*/5 * * * *',
    'select app_private.yarnhub_cleanup_farm_news_and_history();');
end $$;
