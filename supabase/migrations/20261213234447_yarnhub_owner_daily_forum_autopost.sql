-- YarnHub Owner daily forum autoposting
create table if not exists app_private.yarnhub_owner_forum_autopost_settings (
  singleton boolean primary key default true check (singleton),
  enabled boolean not null default true,
  last_run_at timestamptz,
  updated_at timestamptz not null default now()
);
insert into app_private.yarnhub_owner_forum_autopost_settings(singleton,enabled)
values (true,true) on conflict(singleton) do nothing;

create table if not exists app_private.yarnhub_owner_forum_autopost_templates (
  id bigint generated always as identity primary key,
  category_id uuid not null references public.forum_categories(id) on delete cascade,
  post_type text not null check (post_type in ('discussion','question','tip','challenge','announcement')),
  title text not null check (length(trim(title)) between 4 and 140),
  body text not null check (length(trim(body)) between 1 and 12000),
  active boolean not null default true,
  sort_order integer not null default 0
);
create index if not exists yarnhub_owner_forum_autopost_templates_category_idx
  on app_private.yarnhub_owner_forum_autopost_templates(category_id,sort_order,id) where active;

create table if not exists app_private.yarnhub_owner_forum_autopost_log (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.forum_categories(id) on delete cascade,
  local_post_date date not null,
  topic_id uuid not null unique references public.forum_topics(id) on delete cascade,
  post_type text not null,
  created_at timestamptz not null default now(),
  unique(category_id,local_post_date)
);

insert into app_private.yarnhub_owner_forum_autopost_templates(category_id,post_type,title,body,sort_order)
select c.id,v.post_type,v.title,v.body,v.sort_order
from (values
('general','discussion','What makes a community feel like home?','A good community is more than a list of members. It is the way people welcome one another, share ideas and show up consistently. What makes an online community feel welcoming to you?',1),
('general','question','What is one thing you are grateful for today?','Let us start a positive conversation. Share one small or big thing you appreciate today. It could be a person, an opportunity, a lesson or simply a peaceful moment.',2),
('general','challenge','The 3-line introduction challenge','Introduce yourself to the community in just three lines: where you are joining from, one thing you enjoy and one topic you would love to discuss. Let us get to know one another.',3),
('general','announcement','A fresh day to connect on YarnHub','Welcome to a new day on YarnHub. Explore a forum, join a conversation and make room for someone else’s voice. Keep discussions respectful, useful and welcoming.',4),

('tech-zone','question','Which technology has changed your daily life most?','From artificial intelligence to cloud tools and mobile apps, technology keeps changing how we work and communicate. Which technology has made the biggest difference in your everyday life, and why?',1),
('tech-zone','tip','Tech tip: keep your important accounts safer','Use a unique password for every important account, turn on two-step verification where available and never share one-time login codes. What security habit would you add to this list?',2),
('tech-zone','discussion','Is AI making people more productive or more dependent?','AI tools can help with research, writing, learning and repetitive tasks, but they also require good judgement. Where has AI genuinely helped you, and where should people be more careful?',3),
('tech-zone','challenge','Share one useful tech shortcut','Tell the community about one phone, computer or app shortcut that saves you time. Explain how to use it so another member can try it today.',4),

('web-zone','question','What makes you trust a website?','When you visit a new website, what do you check first: its design, security, speed, contact details, reviews or something else? Share the signs that make a website feel trustworthy.',1),
('web-zone','tip','Web tip: check links before opening them','Before entering a password or payment detail, check the website address carefully. Watch for misspellings, unexpected redirects and requests for sensitive information. Share other simple ways you spot suspicious links.',2),
('web-zone','challenge','Recommend one genuinely useful website','Share a website or free online tool that solves a real problem. Tell us what it does, who it helps and whether it has a free option.',3),
('web-zone','discussion','What should every good website get right?','A useful website should be easy to navigate, readable on a phone, accessible and clear about what it offers. Which one of these matters most to you, and what frustrates you online?',4),

('entertainment','question','Which film or series would you recommend today?','Give the community one recommendation worth watching. Tell us the title, genre and what makes it memorable without spoiling the story.',1),
('entertainment','discussion','Are classic movies better than modern releases?','Older films often have a different style, while modern productions bring new technology and storytelling approaches. Which era do you enjoy more, and what is one example?',2),
('entertainment','challenge','Describe your favourite show without naming it','Give us three clues about a film, series or character you love. Let other members guess the title in the replies.',3),
('entertainment','announcement','Keep the entertainment forum lively','Today is a good day to discover something new. Share recommendations, discuss performances and remember to keep spoilers clearly marked for members who have not watched yet.',4),

('african-community','question','What is one African tradition more people should know?','Africa is rich in languages, food, music, history and local traditions. Share a tradition from your community that you think deserves more appreciation. Tell us what it means.',1),
('african-community','discussion','What can connect African communities across borders?','Culture, education, business, travel and digital communities all create opportunities to connect. What practical thing could help people across African countries understand and support one another better?',2),
('african-community','challenge','Teach us one phrase from your language','Write a short greeting or everyday phrase in a language you speak, then explain its meaning and pronunciation. Let us learn from one another respectfully.',3),
('african-community','announcement','Celebrating the voices of our African community','Every member brings a different experience and perspective. Let us make this forum a place where people can share local knowledge, celebrate achievements and learn across borders.',4),

('mobile-phones','question','What matters most when choosing a new phone?','Battery life, camera quality, performance, software updates, durability and price all matter. Which feature is your number-one priority, and what phone has served you well?',1),
('mobile-phones','tip','Phone tip: make your battery last longer','Reduce unnecessary background activity, keep your software updated and avoid extreme heat. Battery settings can also show which apps use the most power. What battery-saving habit works for you?',2),
('mobile-phones','discussion','How long should a good smartphone last?','Some people upgrade every year, while others keep a phone until it can no longer meet their needs. How long do you think a well-maintained smartphone should last?',3),
('mobile-phones','challenge','Share one phone feature people overlook','Tell us about a useful Android or iPhone feature that more people should know. Explain where to find it and what it helps you do.',4),

('yarnhub-info','announcement','Your daily YarnHub community check-in','A new day on YarnHub is a chance to learn, contribute and meet people. Visit a forum, take part in a discussion and help keep the community friendly and informative.',1),
('yarnhub-info','question','What feature would improve your YarnHub experience?','We want YarnHub to keep getting better. Which feature, improvement or small detail would make the biggest difference to your experience? Explain how you would use it.',2),
('yarnhub-info','tip','Community tip: make your posts easy to follow','Use a clear title, explain your question and add useful context. If you are sharing a link, tell members why it is relevant. Clear posts make it easier for everyone to help.',3),
('yarnhub-info','challenge','Help a new member feel welcome','When you see a new member joining a discussion, greet them and point them towards a useful forum. Small acts of kindness help a community grow.',4),

('music-lyrics','question','Which song always lifts your mood?','Share a song that changes your mood for the better. Tell us the artist and what you enjoy about it. Please keep lyric excerpts short and focus on your own thoughts.',1),
('music-lyrics','discussion','Do you listen more for the beat or the lyrics?','Some listeners connect with rhythm and production, while others pay close attention to the words and storytelling. What draws you into a song first?',2),
('music-lyrics','challenge','Recommend an emerging African artist','Introduce the community to an artist you think deserves more listeners. Share a song title and what makes their sound stand out.',3),
('music-lyrics','announcement','Today’s music discovery thread','Use this space to exchange music recommendations from different genres and places. Share the artist and track, and tell us why another member should give it a listen.',4)
) as v(slug,post_type,title,body,sort_order)
join public.forum_categories c on c.slug=v.slug
where not exists (
  select 1 from app_private.yarnhub_owner_forum_autopost_templates t
  where t.category_id=c.id and t.title=v.title
);

create or replace function app_private.guard_forum_topic_insert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare v_owner uuid;
begin
  if current_setting('app.yarnhub_owner_autopost',true) = 'on' then
    select r.user_id into v_owner
    from app_private.yarnhub_platform_roles r
    where r.role='owner'
    limit 1;
    if v_owner is null or new.author_id is distinct from v_owner then
      raise exception 'Invalid automated Owner post identity';
    end if;
    new.author_id := v_owner;
  else
    if auth.uid() is null then raise exception 'Sign in to create a topic.'; end if;
    new.author_id := auth.uid();
  end if;
  new.is_pinned:=false;
  new.is_locked:=false;
  new.is_solved:=false;
  new.reply_count:=0;
  new.created_at:=now();
  new.updated_at:=now();
  new.last_activity_at:=now();
  return new;
end;
$function$;

create or replace function app_private.yarnhub_rank_forum_contribution()
returns trigger
language plpgsql
security definer
set search_path = 'public','app_private','pg_temp'
as $function$
declare uid uuid; points integer;
begin
  if current_setting('app.yarnhub_owner_autopost',true) = 'on' then
    return new;
  end if;
  if tg_table_name='forum_topics' then uid:=new.author_id; points:=3; else uid:=new.author_id; points:=1; end if;
  insert into public.yarnhub_member_rank_progress(user_id,lifetime_points,seasonal_points,forum_contributions)
  values(uid,points,points,1)
  on conflict(user_id) do update set
    lifetime_points=public.yarnhub_member_rank_progress.lifetime_points+points,
    seasonal_points=public.yarnhub_member_rank_progress.seasonal_points+points,
    forum_contributions=public.yarnhub_member_rank_progress.forum_contributions+1,
    updated_at=now();
  perform app_private.yarnhub_refresh_member_rank(uid);
  return new;
end
$function$;

create or replace function app_private.yarnhub_owner_forum_autopost_run()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_enabled boolean;
  v_owner uuid;
  v_today date := (now() at time zone 'Africa/Lagos')::date;
  v_category record;
  v_template record;
  v_count integer;
  v_offset integer;
  v_topic uuid;
  v_created integer := 0;
  v_skipped integer := 0;
begin
  perform pg_advisory_xact_lock(hashtext('yarnhub-owner-forum-autopost'));
  select s.enabled into v_enabled
  from app_private.yarnhub_owner_forum_autopost_settings s
  where s.singleton=true;
  if not coalesce(v_enabled,false) then
    return jsonb_build_object('status','paused','created',0,'skipped',0,'local_date',v_today);
  end if;
  select r.user_id into v_owner
  from app_private.yarnhub_platform_roles r
  where r.role='owner'
  limit 1;
  if v_owner is null then raise exception 'Permanent Owner account is not configured'; end if;

  perform set_config('app.yarnhub_owner_autopost','on',true);
  for v_category in
    select c.id,c.name,c.slug from public.forum_categories c order by c.sort_order,c.name
  loop
    if exists (
      select 1 from app_private.yarnhub_owner_forum_autopost_log l
      where l.category_id=v_category.id and l.local_post_date=v_today
    ) then
      v_skipped:=v_skipped+1;
      continue;
    end if;
    select count(*) into v_count
    from app_private.yarnhub_owner_forum_autopost_templates t
    where t.category_id=v_category.id and t.active=true;
    if v_count=0 then
      v_skipped:=v_skipped+1;
      continue;
    end if;
    v_offset := mod((v_today-date '2026-01-01'),v_count);
    select t.id,t.post_type,t.title,t.body into v_template
    from app_private.yarnhub_owner_forum_autopost_templates t
    where t.category_id=v_category.id and t.active=true
    order by t.sort_order,t.id
    offset v_offset limit 1;

    insert into public.forum_topics(category_id,author_id,title,body,visibility)
    values(v_category.id,v_owner,v_template.title,v_template.body,'public')
    returning id into v_topic;

    insert into app_private.yarnhub_owner_forum_autopost_log(category_id,local_post_date,topic_id,post_type)
    values(v_category.id,v_today,v_topic,v_template.post_type);
    v_created:=v_created+1;
  end loop;
  update app_private.yarnhub_owner_forum_autopost_settings
  set last_run_at=now(),updated_at=now()
  where singleton=true and v_created>0;
  return jsonb_build_object('status','completed','created',v_created,'skipped',v_skipped,'local_date',v_today);
end;
$function$;

create or replace function public.yarnhub_owner_forum_autopost_status()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare v_result jsonb;
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  ) then raise exception 'Owner access required'; end if;
  select jsonb_build_object(
    'enabled',s.enabled,
    'last_run_at',s.last_run_at,
    'today_count',(select count(*) from app_private.yarnhub_owner_forum_autopost_log l where l.local_post_date=(now() at time zone 'Africa/Lagos')::date),
    'forum_count',(select count(*) from public.forum_categories),
    'recent_posts',coalesce((
      select jsonb_agg(jsonb_build_object('category',c.name,'title',t.title,'created_at',l.created_at,'post_type',l.post_type) order by l.created_at desc)
      from app_private.yarnhub_owner_forum_autopost_log l
      join public.forum_categories c on c.id=l.category_id
      join public.forum_topics t on t.id=l.topic_id
      order by l.created_at desc limit 10
    ),'[]'::jsonb)
  ) into v_result
  from app_private.yarnhub_owner_forum_autopost_settings s where s.singleton=true;
  return coalesce(v_result,'{}'::jsonb);
end;
$function$;

create or replace function public.yarnhub_owner_set_forum_autopost_enabled(p_enabled boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  ) then raise exception 'Owner access required'; end if;
  update app_private.yarnhub_owner_forum_autopost_settings
  set enabled=p_enabled,updated_at=now() where singleton=true;
  return jsonb_build_object('success',true,'enabled',p_enabled);
end;
$function$;

create or replace function public.yarnhub_owner_run_forum_autopost()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  ) then raise exception 'Owner access required'; end if;
  return app_private.yarnhub_owner_forum_autopost_run();
end;
$function$;

revoke all on function public.yarnhub_owner_forum_autopost_status() from public,anon;
revoke all on function public.yarnhub_owner_set_forum_autopost_enabled(boolean) from public,anon;
revoke all on function public.yarnhub_owner_run_forum_autopost() from public,anon;
grant execute on function public.yarnhub_owner_forum_autopost_status() to authenticated;
grant execute on function public.yarnhub_owner_set_forum_autopost_enabled(boolean) to authenticated;
grant execute on function public.yarnhub_owner_run_forum_autopost() to authenticated;

do $$
begin
  if exists(select 1 from cron.job where jobname='yarnhub-owner-daily-forum-posts') then
    perform cron.unschedule('yarnhub-owner-daily-forum-posts');
  end if;
end $$;
select cron.schedule(
  'yarnhub-owner-daily-forum-posts',
  '*/5 * * * *',
  $$select app_private.yarnhub_owner_forum_autopost_run();$$
);


create or replace function public.yarnhub_owner_forum_autopost_status()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare v_result jsonb;
begin
  if auth.uid() is null or not exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  ) then raise exception 'Owner access required'; end if;
  select jsonb_build_object(
    'enabled',s.enabled,
    'last_run_at',s.last_run_at,
    'today_count',(select count(*) from app_private.yarnhub_owner_forum_autopost_log l where l.local_post_date=(now() at time zone 'Africa/Lagos')::date),
    'forum_count',(select count(*) from public.forum_categories),
    'recent_posts',coalesce((
      select jsonb_agg(jsonb_build_object('category',x.category,'title',x.title,'created_at',x.created_at,'post_type',x.post_type) order by x.created_at desc)
      from (
        select c.name as category,t.title,l.created_at,l.post_type
        from app_private.yarnhub_owner_forum_autopost_log l
        join public.forum_categories c on c.id=l.category_id
        join public.forum_topics t on t.id=l.topic_id
        order by l.created_at desc limit 10
      ) x
    ),'[]'::jsonb)
  ) into v_result
  from app_private.yarnhub_owner_forum_autopost_settings s where s.singleton=true;
  return coalesce(v_result,'{}'::jsonb);
end;
$function$;

revoke all on function app_private.yarnhub_owner_forum_autopost_run() from public,anon,authenticated;
