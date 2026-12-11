-- YarnHub Shout interactions, VIP mentions, notifications and achievement announcements.
-- The original Shout tables are created by 20261211000000_create_yarnhub_shout_system.sql.

create table if not exists app_private.yarnhub_shout_likes (
  shout_id bigint not null references app_private.yarnhub_shouts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (shout_id,user_id)
);
create table if not exists app_private.yarnhub_shout_comments (
  id bigint generated always as identity primary key,
  shout_id bigint not null references app_private.yarnhub_shouts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  parent_comment_id bigint references app_private.yarnhub_shout_comments(id) on delete cascade,
  content text not null check (char_length(btrim(content)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists yarnhub_shout_comments_recent_idx on app_private.yarnhub_shout_comments(shout_id,created_at);
create table if not exists app_private.yarnhub_shout_reposts (
  shout_id bigint not null references app_private.yarnhub_shouts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (shout_id,user_id)
);
create table if not exists app_private.yarnhub_shout_notifications (
  id bigint generated always as identity primary key,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  shout_id bigint references app_private.yarnhub_shouts(id) on delete cascade,
  comment_id bigint references app_private.yarnhub_shout_comments(id) on delete cascade,
  notification_type text not null check (notification_type in ('like','comment','reply','tag','repost','achievement')),
  message text not null,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists yarnhub_shout_notifications_user_idx on app_private.yarnhub_shout_notifications(recipient_id,created_at desc);
create table if not exists app_private.yarnhub_shout_achievement_events (
  event_key text primary key,
  shout_id bigint references app_private.yarnhub_shouts(id) on delete set null,
  created_at timestamptz not null default now()
);
alter table app_private.yarnhub_shout_likes enable row level security;
alter table app_private.yarnhub_shout_comments enable row level security;
alter table app_private.yarnhub_shout_reposts enable row level security;
alter table app_private.yarnhub_shout_notifications enable row level security;
alter table app_private.yarnhub_shout_achievement_events enable row level security;
revoke all on app_private.yarnhub_shout_likes,app_private.yarnhub_shout_comments,app_private.yarnhub_shout_reposts,app_private.yarnhub_shout_notifications,app_private.yarnhub_shout_achievement_events from anon,authenticated;

create or replace function app_private.yarnhub_shout_handle_tags()
returns trigger language plpgsql security definer set search_path=''
as $$
declare is_vip boolean;
begin
 if new.user_id=(select id from public.profiles where username='system_1') then return new; end if;
 if new.content ~* '(^|[^a-z0-9_])@[a-z0-9_]{2,30}' then
  select exists(select 1 from app_private.yarnhub_vip_memberships v where v.user_id=new.user_id and (v.expires_at is null or v.expires_at>now())) into is_vip;
  if not is_vip then raise exception 'Only active VIP members can tag people in Shouts or comments.'; end if;
 end if;
 return new;
end $$;
drop trigger if exists yarnhub_shout_vip_tag_gate on app_private.yarnhub_shouts;
create trigger yarnhub_shout_vip_tag_gate before insert or update of content on app_private.yarnhub_shouts for each row execute function app_private.yarnhub_shout_handle_tags();
drop trigger if exists yarnhub_shout_comment_vip_tag_gate on app_private.yarnhub_shout_comments;
create trigger yarnhub_shout_comment_vip_tag_gate before insert or update of content on app_private.yarnhub_shout_comments for each row execute function app_private.yarnhub_shout_handle_tags();

create or replace function app_private.yarnhub_shout_notify_tags()
returns trigger language plpgsql security definer set search_path=''
as $$
declare tag text; target uuid; author_name text;
begin
 select coalesce(p.display_name,p.username) into author_name from public.profiles p where p.id=new.user_id;
 for tag in select distinct lower((x.parts)[1]) from regexp_matches(new.content,'@([a-zA-Z0-9_]{2,30})','g') as x(parts)
 loop
  select p.id into target from public.profiles p where lower(p.username)=tag limit 1;
  if target is not null and target<>new.user_id then
   insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message)
   values(target,new.user_id,new.id,'tag',author_name||' tagged you in a Shout.');
  end if;
 end loop;
 return new;
end $$;
drop trigger if exists yarnhub_shout_tag_notifications on app_private.yarnhub_shouts;
create trigger yarnhub_shout_tag_notifications after insert on app_private.yarnhub_shouts for each row execute function app_private.yarnhub_shout_notify_tags();

create or replace function app_private.yarnhub_shout_comment_tag_notifications()
returns trigger language plpgsql security definer set search_path=''
as $$
declare tag text; target uuid; author_name text; parent_author uuid;
begin
 select coalesce(p.display_name,p.username) into author_name from public.profiles p where p.id=new.user_id;
 select c.user_id into parent_author from app_private.yarnhub_shout_comments c where c.id=new.parent_comment_id;
 if parent_author is not null and parent_author<>new.user_id then
  insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,comment_id,notification_type,message)
  values(parent_author,new.user_id,new.shout_id,new.id,'reply',author_name||' replied to your comment.');
 else
  insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,comment_id,notification_type,message)
  select s.user_id,new.user_id,new.shout_id,new.id,'comment',author_name||' commented on your Shout.' from app_private.yarnhub_shouts s where s.id=new.shout_id and s.user_id<>new.user_id;
 end if;
 for tag in select distinct lower((x.parts)[1]) from regexp_matches(new.content,'@([a-zA-Z0-9_]{2,30})','g') as x(parts)
 loop
  select p.id into target from public.profiles p where lower(p.username)=tag limit 1;
  if target is not null and target<>new.user_id then
   insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,comment_id,notification_type,message)
   values(target,new.user_id,new.shout_id,new.id,'tag',author_name||' tagged you in a Shout comment.');
  end if;
 end loop;
 return new;
end $$;
drop trigger if exists yarnhub_shout_comment_notifications on app_private.yarnhub_shout_comments;
create trigger yarnhub_shout_comment_notifications after insert on app_private.yarnhub_shout_comments for each row execute function app_private.yarnhub_shout_comment_tag_notifications();

create or replace function public.yarnhub_shout_toggle_like(p_shout_id bigint)
returns table(liked boolean,like_count bigint) language plpgsql security definer set search_path=''
as $$
declare uid uuid:=auth.uid(); owner_id uuid; actor_name text;
begin
 if uid is null then raise exception 'Sign in to like a Shout.'; end if;
 select s.user_id into owner_id from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now();
 if owner_id is null then raise exception 'This Shout is no longer available.'; end if;
 if exists(select 1 from app_private.yarnhub_shout_likes where shout_id=p_shout_id and user_id=uid) then
  delete from app_private.yarnhub_shout_likes where shout_id=p_shout_id and user_id=uid;
  return query select false,(select count(*) from app_private.yarnhub_shout_likes where shout_id=p_shout_id); return;
 end if;
 insert into app_private.yarnhub_shout_likes(shout_id,user_id) values(p_shout_id,uid) on conflict do nothing;
 if owner_id<>uid then
  select coalesce(p.display_name,p.username) into actor_name from public.profiles p where p.id=uid;
  insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message) values(owner_id,uid,p_shout_id,'like',actor_name||' liked your Shout.');
 end if;
 return query select true,(select count(*) from app_private.yarnhub_shout_likes where shout_id=p_shout_id);
end $$;

create or replace function public.yarnhub_shout_add_comment(p_shout_id bigint,p_content text,p_parent_comment_id bigint default null)
returns table(comment_id bigint,created_at timestamptz) language plpgsql security definer set search_path=''
as $$
declare uid uuid:=auth.uid(); cid bigint;
begin
 if uid is null then raise exception 'Sign in to comment.'; end if;
 if char_length(btrim(coalesce(p_content,''))) not between 1 and 500 then raise exception 'A comment must contain 1 to 500 characters.'; end if;
 if not exists(select 1 from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now()) then raise exception 'This Shout is no longer available.'; end if;
 if p_parent_comment_id is not null and not exists(select 1 from app_private.yarnhub_shout_comments c where c.id=p_parent_comment_id and c.shout_id=p_shout_id) then raise exception 'That comment cannot be replied to.'; end if;
 insert into app_private.yarnhub_shout_comments(shout_id,user_id,parent_comment_id,content) values(p_shout_id,uid,p_parent_comment_id,btrim(p_content)) returning id,app_private.yarnhub_shout_comments.created_at into cid,created_at;
 return query select cid,created_at;
end $$;

create or replace function public.yarnhub_shout_comment_list(p_shout_id bigint)
returns table(id bigint,parent_comment_id bigint,user_id uuid,username text,display_name text,content text,created_at timestamptz)
language sql stable security definer set search_path=''
as $$
 select c.id,c.parent_comment_id,c.user_id,p.username,p.display_name,c.content,c.created_at from app_private.yarnhub_shout_comments c join public.profiles p on p.id=c.user_id where c.shout_id=p_shout_id order by c.created_at asc limit 100
$$;

create or replace function public.yarnhub_shout_toggle_repost(p_shout_id bigint)
returns table(reposted boolean,repost_count bigint) language plpgsql security definer set search_path=''
as $$
declare uid uuid:=auth.uid(); owner_id uuid; actor_name text;
begin
 if uid is null then raise exception 'Sign in to repost.'; end if;
 select s.user_id into owner_id from app_private.yarnhub_shouts s where s.id=p_shout_id and s.expires_at>now();
 if owner_id is null then raise exception 'This Shout is no longer available.'; end if;
 if exists(select 1 from app_private.yarnhub_shout_reposts where shout_id=p_shout_id and user_id=uid) then
  delete from app_private.yarnhub_shout_reposts where shout_id=p_shout_id and user_id=uid;
  return query select false,(select count(*) from app_private.yarnhub_shout_reposts where shout_id=p_shout_id); return;
 end if;
 insert into app_private.yarnhub_shout_reposts(shout_id,user_id) values(p_shout_id,uid) on conflict do nothing;
 if owner_id<>uid then
  select coalesce(p.display_name,p.username) into actor_name from public.profiles p where p.id=uid;
  insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message) values(owner_id,uid,p_shout_id,'repost',actor_name||' reposted your Shout.');
 end if;
 return query select true,(select count(*) from app_private.yarnhub_shout_reposts where shout_id=p_shout_id);
end $$;

create or replace function public.yarnhub_shout_interactions(p_shout_id bigint)
returns table(like_count bigint,comment_count bigint,repost_count bigint,liked boolean,reposted boolean)
language plpgsql stable security definer set search_path=''
as $$
declare uid uuid:=auth.uid();
begin
 return query select
 (select count(*) from app_private.yarnhub_shout_likes where shout_id=p_shout_id),
 (select count(*) from app_private.yarnhub_shout_comments where shout_id=p_shout_id),
 (select count(*) from app_private.yarnhub_shout_reposts where shout_id=p_shout_id),
 (uid is not null and exists(select 1 from app_private.yarnhub_shout_likes where shout_id=p_shout_id and user_id=uid)),
 (uid is not null and exists(select 1 from app_private.yarnhub_shout_reposts where shout_id=p_shout_id and user_id=uid));
end $$;

create or replace function public.yarnhub_shout_notifications_list(p_limit integer default 30)
returns table(id bigint,shout_id bigint,notification_type text,message text,is_read boolean,created_at timestamptz,actor_username text,actor_display_name text)
language plpgsql security definer set search_path=''
as $$
declare uid uuid:=auth.uid();
begin
 if uid is null then raise exception 'Sign in to view Shout notifications.'; end if;
 return query select n.id,n.shout_id,n.notification_type,n.message,n.is_read,n.created_at,p.username,p.display_name from app_private.yarnhub_shout_notifications n left join public.profiles p on p.id=n.actor_id where n.recipient_id=uid order by n.created_at desc limit greatest(1,least(coalesce(p_limit,30),100));
end $$;

create or replace function public.yarnhub_shout_notification_read(p_notification_id bigint)
returns boolean language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'Sign in required.'; end if;
 update app_private.yarnhub_shout_notifications set is_read=true where id=p_notification_id and recipient_id=auth.uid();
 return found;
end $$;

create or replace function app_private.yarnhub_shout_achievement(p_user_id uuid,p_message text,p_event_key text)
returns void language plpgsql security definer set search_path=''
as $$
declare sys_id uuid; new_shout_id bigint;
begin
 select id into sys_id from public.profiles where username='system_1';
 if sys_id is null or p_user_id is null or p_user_id=sys_id then return; end if;
 insert into app_private.yarnhub_shout_achievement_events(event_key) values(p_event_key) on conflict do nothing;
 if not found then return; end if;
 insert into app_private.yarnhub_shouts(user_id,content) values(sys_id,p_message) returning id into new_shout_id;
 update app_private.yarnhub_shout_achievement_events set shout_id=new_shout_id where event_key=p_event_key;
 insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message) values(p_user_id,sys_id,new_shout_id,'achievement','YarnHub posted an achievement about you.');
end $$;

create or replace function app_private.yarnhub_shout_member_day_announcement()
returns trigger language plpgsql security definer set search_path=''
as $$
declare uname text; dname text;
begin
 if new.rank=1 then
  select username,coalesce(display_name,username) into uname,dname from public.profiles where id=new.user_id;
  perform app_private.yarnhub_shout_achievement(new.user_id,'🏆 Member of the Day: @'||uname||' ('||dname||') has claimed 1st place and won '||new.credits::text||' Credits + '||new.gold_coins::text||' Gold Coins!','member-day-'||new.competition_date::text);
 end if;
 return new;
end $$;
drop trigger if exists yarnhub_shout_member_day_winner on app_private.yarnhub_member_day_awards;
create trigger yarnhub_shout_member_day_winner after insert on app_private.yarnhub_member_day_awards for each row execute function app_private.yarnhub_shout_member_day_announcement();

create or replace function app_private.yarnhub_shout_game_winner_announcement()
returns trigger language plpgsql security definer set search_path=''
as $$
declare winner uuid; uname text; dname text; game_label text;
begin
 if new.status='settled' and old.status is distinct from new.status and coalesce(array_length(new.winner_ids,1),0)>0 then
  game_label:=case new.game_code when 'jack-n-mate' then 'Jack n Mate' else replace(initcap(new.game_code),'-',' ') end;
  foreach winner in array new.winner_ids loop
   select username,coalesce(display_name,username) into uname,dname from public.profiles where id=winner;
   if uname is not null then perform app_private.yarnhub_shout_achievement(winner,'🎉 Congratulations @'||uname||' ('||dname||') — winner of a YarnHub '||game_label||' round!','game-'||new.id::text||'-'||winner::text); end if;
  end loop;
 end if;
 return new;
end $$;
drop trigger if exists yarnhub_shout_game_winner on app_private.yarnhub_game_rounds;
create trigger yarnhub_shout_game_winner after update of status on app_private.yarnhub_game_rounds for each row execute function app_private.yarnhub_shout_game_winner_announcement();

create or replace function app_private.yarnhub_shout_staff_announcement()
returns trigger language plpgsql security definer set search_path=''
as $$
declare uname text; dname text; role_label text;
begin
 if new.action in ('assign','appointed','promote') and new.new_role is not null then
  select username,coalesce(display_name,username) into uname,dname from public.profiles where id=new.target_user_id;
  role_label:=initcap(replace(new.new_role,'_',' '));
  if uname is not null then perform app_private.yarnhub_shout_achievement(new.target_user_id,'⭐ Congratulations @'||uname||' ('||dname||') on the new YarnHub role: '||role_label||'!','staff-role-'||new.id::text); end if;
 end if;
 return new;
end $$;
drop trigger if exists yarnhub_shout_staff_appointment on app_private.yarnhub_platform_role_events;
create trigger yarnhub_shout_staff_appointment after insert on app_private.yarnhub_platform_role_events for each row execute function app_private.yarnhub_shout_staff_announcement();

create or replace function app_private.yarnhub_shout_vip_announcement()
returns trigger language plpgsql security definer set search_path=''
as $$
declare target uuid; uname text; dname text; plan_label text;
begin
 if new.event_type not in ('purchase','gift_received') then return new; end if;
 target:=coalesce(new.recipient_id,new.actor_id);
 select username,coalesce(display_name,username) into uname,dname from public.profiles where id=target;
 if uname is not null then
  plan_label:=case new.plan_code when 'month_1' then '1-month VIP' when 'month_3' then '3-month VIP' when 'month_6' then '6-month VIP' when 'year_1' then '1-year VIP' when 'lifetime' then 'Lifetime VIP' else 'VIP membership' end;
  perform app_private.yarnhub_shout_achievement(target,'💎 Welcome to VIP, @'||uname||' ('||dname||')! Your '||plan_label||' membership is now active.','vip-'||new.id::text);
 end if;
 return new;
end $$;
drop trigger if exists yarnhub_shout_vip_announcement on app_private.yarnhub_vip_events;
create trigger yarnhub_shout_vip_announcement after insert on app_private.yarnhub_vip_events for each row execute function app_private.yarnhub_shout_vip_announcement();

revoke all on function public.yarnhub_shout_toggle_like(bigint) from public,anon;
revoke all on function public.yarnhub_shout_add_comment(bigint,text,bigint) from public,anon;
revoke all on function public.yarnhub_shout_toggle_repost(bigint) from public,anon;
revoke all on function public.yarnhub_shout_notifications_list(integer) from public,anon;
revoke all on function public.yarnhub_shout_notification_read(bigint) from public,anon;
revoke all on function public.yarnhub_shout_comment_list(bigint) from public;
revoke all on function public.yarnhub_shout_interactions(bigint) from public;
grant execute on function public.yarnhub_shout_toggle_like(bigint) to authenticated;
grant execute on function public.yarnhub_shout_add_comment(bigint,text,bigint) to authenticated;
grant execute on function public.yarnhub_shout_comment_list(bigint) to anon,authenticated;
grant execute on function public.yarnhub_shout_toggle_repost(bigint) to authenticated;
grant execute on function public.yarnhub_shout_interactions(bigint) to anon,authenticated;
grant execute on function public.yarnhub_shout_notifications_list(integer) to authenticated;
grant execute on function public.yarnhub_shout_notification_read(bigint) to authenticated;
