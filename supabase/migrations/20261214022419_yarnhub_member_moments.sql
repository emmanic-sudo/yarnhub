-- YarnHub Member Moments
-- Photos are compressed in the browser and capped at 1 MB in Storage.
-- A member may publish up to three moments per rolling 24-hour period.
-- Moment rows, likes, comments, reports and their Storage objects expire after seven days.
-- The secret-protected Storage cleanup Edge Function is scheduled separately; its secret is intentionally not stored in Git.

create extension if not exists pg_net with schema extensions;

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('yarnhub-member-moments','yarnhub-member-moments',true,1048576,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=true,file_size_limit=1048576,allowed_mime_types=array['image/jpeg','image/png','image/webp'];

create table if not exists public.yarnhub_member_moments (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 caption text not null default '' check (char_length(caption)<=500),
 image_path text not null,
 status text not null default 'active' check (status in ('active','hidden','expired')),
 created_at timestamptz not null default now(),
 expires_at timestamptz not null default (now()+interval '7 days'),
 constraint yarnhub_member_moments_expiry_check check (expires_at>created_at)
);
create index if not exists yarnhub_member_moments_feed_idx on public.yarnhub_member_moments(status,created_at desc);
create index if not exists yarnhub_member_moments_user_idx on public.yarnhub_member_moments(user_id,created_at desc);

create table if not exists public.yarnhub_moment_likes (
 id uuid primary key default gen_random_uuid(),
 moment_id uuid not null references public.yarnhub_member_moments(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 created_at timestamptz not null default now(),
 unique(moment_id,user_id)
);
create index if not exists yarnhub_moment_likes_moment_idx on public.yarnhub_moment_likes(moment_id);

create table if not exists public.yarnhub_moment_comments (
 id uuid primary key default gen_random_uuid(),
 moment_id uuid not null references public.yarnhub_member_moments(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 body text not null check (char_length(btrim(body)) between 1 and 500),
 created_at timestamptz not null default now()
);
create index if not exists yarnhub_moment_comments_moment_idx on public.yarnhub_moment_comments(moment_id,created_at asc);

create table if not exists public.yarnhub_moment_reports (
 id uuid primary key default gen_random_uuid(),
 moment_id uuid not null references public.yarnhub_member_moments(id) on delete cascade,
 reporter_user_id uuid not null references public.profiles(id) on delete cascade,
 reason text not null check (reason in ('Inappropriate content','Harassment','Spam','Other')),
 details text not null default '' check (char_length(details)<=500),
 created_at timestamptz not null default now(),
 unique(moment_id,reporter_user_id)
);

alter table public.yarnhub_member_moments enable row level security;
alter table public.yarnhub_moment_likes enable row level security;
alter table public.yarnhub_moment_comments enable row level security;
alter table public.yarnhub_moment_reports enable row level security;

revoke all on public.yarnhub_member_moments,public.yarnhub_moment_likes,public.yarnhub_moment_comments,public.yarnhub_moment_reports from anon,authenticated;
grant select,insert,delete,update on public.yarnhub_member_moments to authenticated;
grant select,insert,delete on public.yarnhub_moment_likes to authenticated;
grant select,insert,delete on public.yarnhub_moment_comments to authenticated;
grant insert,select on public.yarnhub_moment_reports to authenticated;

drop policy if exists "Members read visible moments and expired cleanup paths" on public.yarnhub_member_moments;
create policy "Members read visible moments and expired cleanup paths" on public.yarnhub_member_moments for select to authenticated
using ((status='active' and expires_at>now()) or user_id=(select auth.uid()) or (select public.yarnhub_is_support_staff()));
drop policy if exists "Members create own moments" on public.yarnhub_member_moments;
create policy "Members create own moments" on public.yarnhub_member_moments for insert to authenticated
with check (user_id=(select auth.uid()) and status='active' and expires_at>now() and expires_at<=created_at+interval '7 days 1 minute' and (storage.foldername(image_path))[1]=(select auth.uid())::text);
drop policy if exists "Owners delete own moments and staff moderate" on public.yarnhub_member_moments;
create policy "Owners delete own moments and staff moderate" on public.yarnhub_member_moments for delete to authenticated
using (user_id=(select auth.uid()) or (select public.yarnhub_is_support_staff()));
drop policy if exists "Staff hide moments" on public.yarnhub_member_moments;
create policy "Staff hide moments" on public.yarnhub_member_moments for update to authenticated
using ((select public.yarnhub_is_support_staff())) with check ((select public.yarnhub_is_support_staff()));

drop policy if exists "Members read moment likes" on public.yarnhub_moment_likes;
create policy "Members read moment likes" on public.yarnhub_moment_likes for select to authenticated
using (exists(select 1 from public.yarnhub_member_moments m where m.id=moment_id and m.status='active' and m.expires_at>now()));
drop policy if exists "Members like active moments" on public.yarnhub_moment_likes;
create policy "Members like active moments" on public.yarnhub_moment_likes for insert to authenticated
with check (user_id=(select auth.uid()) and exists(select 1 from public.yarnhub_member_moments m where m.id=moment_id and m.status='active' and m.expires_at>now()));
drop policy if exists "Members remove own likes" on public.yarnhub_moment_likes;
create policy "Members remove own likes" on public.yarnhub_moment_likes for delete to authenticated using (user_id=(select auth.uid()));

drop policy if exists "Members read comments on active moments" on public.yarnhub_moment_comments;
create policy "Members read comments on active moments" on public.yarnhub_moment_comments for select to authenticated
using (exists(select 1 from public.yarnhub_member_moments m where m.id=moment_id and m.status='active' and m.expires_at>now()));
drop policy if exists "Members comment on active moments" on public.yarnhub_moment_comments;
create policy "Members comment on active moments" on public.yarnhub_moment_comments for insert to authenticated
with check (user_id=(select auth.uid()) and exists(select 1 from public.yarnhub_member_moments m where m.id=moment_id and m.status='active' and m.expires_at>now()));
drop policy if exists "Members delete own comments" on public.yarnhub_moment_comments;
create policy "Members delete own comments" on public.yarnhub_moment_comments for delete to authenticated using (user_id=(select auth.uid()));

drop policy if exists "Members report active moments" on public.yarnhub_moment_reports;
create policy "Members report active moments" on public.yarnhub_moment_reports for insert to authenticated
with check (reporter_user_id=(select auth.uid()) and exists(select 1 from public.yarnhub_member_moments m where m.id=moment_id and m.status='active' and m.expires_at>now()));
drop policy if exists "Staff read moment reports" on public.yarnhub_moment_reports;
create policy "Staff read moment reports" on public.yarnhub_moment_reports for select to authenticated using ((select public.yarnhub_is_support_staff()));

drop policy if exists "Members upload own moment images" on storage.objects;
create policy "Members upload own moment images" on storage.objects for insert to authenticated
with check (bucket_id='yarnhub-member-moments' and (storage.foldername(name))[1]=(select auth.uid())::text);
drop policy if exists "Owners or staff delete moment images" on storage.objects;
create policy "Owners or staff delete moment images" on storage.objects for delete to authenticated
using (bucket_id='yarnhub-member-moments' and ((storage.foldername(name))[1]=(select auth.uid())::text or (select public.yarnhub_is_support_staff())));

create schema if not exists app_private;
create table if not exists app_private.yarnhub_moment_submission_log (
 id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 created_at timestamptz not null default now()
);
create index if not exists yarnhub_moment_submission_log_user_time_idx on app_private.yarnhub_moment_submission_log(user_id,created_at desc);
alter table app_private.yarnhub_moment_submission_log enable row level security;
revoke all on app_private.yarnhub_moment_submission_log from public,anon,authenticated;

create or replace function public.yarnhub_enforce_moment_daily_limit()
returns trigger language plpgsql security definer set search_path=''
as $$
declare n integer;
begin
 if auth.uid() is null or new.user_id is distinct from auth.uid() then raise exception 'Sign in is required to share a moment.'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
 select count(*) into n from app_private.yarnhub_moment_submission_log where user_id=auth.uid() and created_at>now()-interval '24 hours';
 if n>=3 then raise exception 'You can share up to 3 moments every 24 hours.'; end if;
 new.created_at=now(); new.expires_at=now()+interval '7 days'; new.status='active';
 insert into app_private.yarnhub_moment_submission_log(user_id) values(auth.uid());
 return new;
end; $$;
revoke all on function public.yarnhub_enforce_moment_daily_limit() from public,anon,authenticated;
drop trigger if exists yarnhub_moment_daily_limit_trigger on public.yarnhub_member_moments;
create trigger yarnhub_moment_daily_limit_trigger before insert on public.yarnhub_member_moments
for each row when (new.status='active') execute function public.yarnhub_enforce_moment_daily_limit();

create or replace function public.yarnhub_moment_cleanup_expired()
returns integer language plpgsql security definer set search_path=''
as $$
declare n integer;
begin
 update public.yarnhub_member_moments set status='expired' where status='active' and expires_at<=now();
 get diagnostics n=row_count;
 delete from app_private.yarnhub_moment_submission_log where created_at<now()-interval '30 days';
 return n;
end; $$;
revoke all on function public.yarnhub_moment_cleanup_expired() from public,anon,authenticated;

select cron.unschedule(jobid) from cron.job where jobname='yarnhub-member-moments-expiry';
select cron.schedule('yarnhub-member-moments-expiry','*/5 * * * *',$$select public.yarnhub_moment_cleanup_expired();$$);
