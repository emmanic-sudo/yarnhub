-- Source-preserved non-football app_private routines. Re-applicable after 0005.
CREATE OR REPLACE FUNCTION app_private.forum_can_read_topic(p_topic_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from public.forum_topics t where t.id=p_topic_id and (t.visibility='public' or t.author_id=auth.uid() or app_private.is_forum_moderator(t.category_id)));
$function$;

CREATE OR REPLACE FUNCTION app_private.forum_reply_activity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t public.forum_topics%rowtype;
begin
 if tg_op='INSERT' then
   update public.forum_topics set reply_count=reply_count+1,last_activity_at=now(),updated_at=now()
   where id=new.topic_id returning * into t;
   insert into public.forum_notifications(user_id,actor_id,topic_id,reply_id,notification_type)
   select targets.user_id,new.author_id,new.topic_id,new.id,targets.notification_type
   from (
     select t.author_id as user_id,case when new.quote_reply_id is not null then 'quote' else 'reply' end as notification_type
     union
     select f.user_id,'followed_discussion' from public.forum_follows f where f.topic_id=new.topic_id
     union
     select r.author_id,'quote' from public.forum_replies r where r.id=new.quote_reply_id
   ) targets
   where targets.user_id<>new.author_id
   on conflict do nothing;
   return new;
 elsif tg_op='DELETE' then
   update public.forum_topics set reply_count=greatest(0,reply_count-1),last_activity_at=now(),updated_at=now()
   where id=old.topic_id;
   return old;
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.forum_reply_like_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare owner_id uuid; topic_key uuid;
begin
 select author_id,topic_id into owner_id,topic_key from public.forum_replies where id=new.reply_id;
 if owner_id is not null and owner_id<>new.user_id then
  insert into public.forum_notifications(user_id,actor_id,topic_id,reply_id,notification_type)
  values(owner_id,new.user_id,topic_key,new.reply_id,'like');
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.forum_topic_like_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare owner_id uuid;
begin
 select author_id into owner_id from public.forum_topics where id=new.topic_id;
 if owner_id is not null and owner_id<>new.user_id then
  insert into public.forum_notifications(user_id,actor_id,topic_id,notification_type)
  values(owner_id,new.user_id,new.topic_id,'like');
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.guard_forum_reply_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare topic_owner uuid; topic_locked boolean; topic_visibility text;
begin
 if auth.uid() is null then raise exception 'Sign in to reply.'; end if;
 select author_id,is_locked,visibility into topic_owner,topic_locked,topic_visibility
 from public.forum_topics where id=new.topic_id;
 if topic_owner is null then raise exception 'Discussion not found.'; end if;
 if topic_locked then raise exception 'This discussion is closed.'; end if;
 if topic_visibility='private' and topic_owner<>auth.uid() and not app_private.is_forum_moderator((select category_id from public.forum_topics where id=new.topic_id)) then
   raise exception 'You cannot reply to this private discussion.';
 end if;
 if new.quote_reply_id is not null and not exists(select 1 from public.forum_replies r where r.id=new.quote_reply_id and r.topic_id=new.topic_id) then
   raise exception 'Quoted reply must belong to this discussion.';
 end if;
 new.author_id:=auth.uid();
 new.created_at:=now();
 new.updated_at:=now();
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.guard_forum_topic_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

CREATE OR REPLACE FUNCTION app_private.guard_forum_topic_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if auth.uid() is not null and old.author_id=auth.uid() and not app_private.is_forum_moderator(old.category_id) then
   if new.author_id<>old.author_id or new.category_id<>old.category_id or new.is_pinned<>old.is_pinned
      or new.reply_count<>old.reply_count or new.last_activity_at<>old.last_activity_at
      or new.created_at<>old.created_at then
     raise exception 'Only forum moderators can change protected topic fields.';
   end if;
   if old.is_locked and new.is_locked=false then raise exception 'Only a moderator can reopen a closed discussion.'; end if;
   if new.visibility<>old.visibility then raise exception 'Discussion privacy cannot be changed after publishing.'; end if;
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.handle_new_yarnhub_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare desired_username text;
begin
 desired_username:=lower(coalesce(nullif(new.raw_user_meta_data->>'username',''),'member_'||replace(left(new.id::text,8),'-','')));
 insert into public.profiles(id,username,display_name,country) values(new.id,desired_username,desired_username,coalesce(nullif(new.raw_user_meta_data->>'country',''),''));
 insert into app_private.profile_details(user_id,birthday,sex,location,site_language,referred_by)
 values(new.id,nullif(new.raw_user_meta_data->>'birthday','')::date,nullif(new.raw_user_meta_data->>'sex',''),nullif(new.raw_user_meta_data->>'location',''),coalesce(nullif(new.raw_user_meta_data->>'site_language',''),'English'),nullif(new.raw_user_meta_data->>'referred_by',''));
 return new;
end; $function$;

CREATE OR REPLACE FUNCTION app_private.is_forum_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select exists(select 1 from app_private.forum_staff_roles s where s.user_id=auth.uid() and s.role='admin'); $function$;

CREATE OR REPLACE FUNCTION app_private.is_forum_moderator(p_category_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    exists (
      select 1
      from app_private.forum_staff_roles s
      where s.user_id = auth.uid()
        and (
          s.role = 'admin'
          or (s.role = 'moderator' and s.category_id = p_category_id)
        )
    )
    or exists (
      select 1
      from app_private.yarnhub_platform_roles r
      where r.user_id = auth.uid()
        and r.role in ('owner','admin','moderator')
    );
$function$;

CREATE OR REPLACE FUNCTION app_private.sync_yarnhub_birthday_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_date date;
begin
  v_date := coalesce(new.birthday, null);
  if v_date is null then
    return new;
  end if;
  insert into public.yarnhub_celebration_events(event_slug,user_id,birthday_date)
  values ('birthday-' || new.user_id::text, new.user_id, v_date)
  on conflict (user_id) do update
    set birthday_date = excluded.birthday_date,
        updated_at = now()
    where public.yarnhub_celebration_events.event_slug <> 'emmanic-birthday-2026';
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_are_friends(p_user_one uuid, p_user_two uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p_user_one is not null and p_user_two is not null and p_user_one<>p_user_two
 and exists(select 1 from public.friend_requests fr
   where fr.status='accepted'
    and ((fr.requester_id=p_user_one and fr.recipient_id=p_user_two)
      or (fr.requester_id=p_user_two and fr.recipient_id=p_user_one)))
 and not exists(select 1 from public.user_blocks b
   where (b.blocker_id=p_user_one and b.blocked_id=p_user_two)
      or (b.blocker_id=p_user_two and b.blocked_id=p_user_one));
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_award_after_farm_progress()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.level>=100 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'level_100'); end if;
  if new.level>=500 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'level_500'); end if;
  if new.level>=1000 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'level_1000'); end if;
  if new.lifetime_fp>=1000000 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'millionaire_farmer'); end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_award_after_farm_sale()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_sales bigint;
begin
  select count(*) into v_sales from app_private.yarnhub_farm_harvest_sales where user_id=new.user_id;
  if v_sales>=1 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'first_harvest'); end if;
  if v_sales>=10 then perform app_private.yarnhub_award_farm_achievement(new.user_id,'ten_harvests'); end if;
  if new.crop_key='watermelon' then perform app_private.yarnhub_award_farm_achievement(new.user_id,'watermelon_harvest'); end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_award_farm_achievement(p_user_id uuid, p_key text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  insert into app_private.yarnhub_farm_achievements(user_id,achievement_key)
  select p_user_id,p_key
  where p_user_id is not null
    and p_key in ('first_harvest','ten_harvests','level_100','level_500','watermelon_harvest','millionaire_farmer','level_1000')
  on conflict(user_id,achievement_key) do nothing;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_can_message(p_sender uuid, p_recipient uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_is_friend boolean:=false;
 v_is_following boolean:=false;
 v_allow_from text:='everyone';
begin
 if auth.uid() is null or auth.uid() is distinct from p_sender
    or p_sender is null or p_recipient is null or p_sender=p_recipient then
   return false;
 end if;
 if exists(select 1 from public.user_blocks b where
   (b.blocker_id=p_sender and b.blocked_id=p_recipient)
   or (b.blocker_id=p_recipient and b.blocked_id=p_sender)) then
   return false;
 end if;
 select exists(select 1 from public.friend_requests fr
   where fr.status='accepted'
    and ((fr.requester_id=p_sender and fr.recipient_id=p_recipient)
      or (fr.requester_id=p_recipient and fr.recipient_id=p_sender)))
 into v_is_friend;
 select exists(select 1 from public.member_follows f
   where f.follower_id=p_sender and f.followed_id=p_recipient)
 into v_is_following;
 select mp.allow_from into v_allow_from
 from public.message_preferences mp where mp.user_id=p_recipient;
 if coalesce(v_allow_from,'everyone')='friends' then
   return v_is_friend;
 end if;
 return v_is_friend or v_is_following;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_can_read_profile_guestbook(p_profile_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_locked boolean := false;
begin
  if v_uid is null or p_profile_user_id is null then
    return false;
  end if;
  if v_uid = p_profile_user_id then
    return true;
  end if;
  if exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = v_uid and b.blocked_id = p_profile_user_id)
       or (b.blocker_id = p_profile_user_id and b.blocked_id = v_uid)
  ) then
    return false;
  end if;
  select coalesce(p.premium_lock_guestbook, false)
     and exists (
       select 1 from app_private.yarnhub_vip_memberships vm
       where vm.user_id = p.id
         and (vm.expires_at is null or vm.expires_at > now())
     )
    into v_locked
  from public.profiles p
  where p.id = p_profile_user_id;
  return not coalesce(v_locked, false);
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_claim_bonus(p_user_id uuid)
 RETURNS TABLE(ok boolean, balance bigint, next_available_at timestamp with time zone, wait_seconds integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  w app_private.yarnhub_bonus_wallets%rowtype;
  claim_id bigint;
  v_amount integer;
  v_daily_cap integer;
  v_claims_today bigint;
begin
  if p_user_id is null then raise exception 'A member account is required'; end if;
  if p_user_id = (select id from public.profiles where username = 'system_1') then
    raise exception 'YarnHub System is a game bot and cannot claim member bonuses';
  end if;

  select yc_claim_amount, yc_daily_claim_cap
    into v_amount, v_daily_cap
  from app_private.yarnhub_economy_settings where id = 1;

  insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at)
  values (p_user_id,0,now())
  on conflict (user_id) do nothing;

  select * into w from app_private.yarnhub_bonus_wallets
  where user_id=p_user_id for update;

  if w.wallet_frozen then raise exception 'Your YarnHub Coins wallet is temporarily frozen'; end if;

  if v_daily_cap is not null then
    select count(*) into v_claims_today
    from app_private.yarnhub_bonus_claims
    where user_id=p_user_id
      and claimed_at >= (now() at time zone 'Africa/Lagos')::date::timestamp at time zone 'Africa/Lagos';
    if v_claims_today >= v_daily_cap then
      return query select false,w.balance,w.next_available_at,
        greatest(1,extract(epoch from (date_trunc('day',now() at time zone 'Africa/Lagos') + interval '1 day') at time zone 'Africa/Lagos' - now())::integer);
      return;
    end if;
  end if;

  if w.next_available_at is not null and w.next_available_at > now() then
    return query select false,w.balance,w.next_available_at,
      greatest(1,ceil(extract(epoch from (w.next_available_at-now())))::integer);
    return;
  end if;

  update app_private.yarnhub_bonus_wallets as wallet
  set balance=wallet.balance+v_amount,
      next_available_at=now()+make_interval(mins => (select yc_claim_interval_minutes from app_private.yarnhub_economy_settings where id=1)),
      updated_at=now()
  where wallet.user_id=p_user_id
  returning wallet.* into w;

  insert into app_private.yarnhub_bonus_claims(user_id,amount)
  values(p_user_id,v_amount) returning id into claim_id;

  insert into app_private.yarnhub_wallet_transactions
    (user_id,currency,amount,transaction_type,source,source_key,balance_after,metadata)
  values
    (p_user_id,'yarnhub_coins',v_amount,'claim','30-minute YC claim','yc-claim-'||claim_id,w.balance,
     jsonb_build_object('claim_id',claim_id));

  insert into app_private.yarnhub_member_day_points(competition_date,user_id,credit_claim_points)
  values((now() at time zone 'Africa/Lagos')::date,p_user_id,3)
  on conflict(competition_date,user_id)
  do update set credit_claim_points=app_private.yarnhub_member_day_points.credit_claim_points+3,
                updated_at=now();

  return query select true,w.balance,w.next_available_at,0;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_claim_gold(p_user_id uuid)
 RETURNS TABLE(ok boolean, balance bigint, next_available_at timestamp with time zone, wait_seconds integer)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  w app_private.yarnhub_gold_wallets%rowtype;
  claim_id bigint;
  v_amount integer;
  v_interval integer;
begin
  if p_user_id is null then raise exception 'A member account is required'; end if;
  if p_user_id=(select id from public.profiles where username='system_1') then
    raise exception 'YarnHub System is a game bot and cannot claim member bonuses';
  end if;

  select gc_claim_amount,gc_claim_interval_minutes into v_amount,v_interval
  from app_private.yarnhub_economy_settings where id=1;

  insert into app_private.yarnhub_gold_wallets(user_id,balance,next_available_at)
  values(p_user_id,0,now()+make_interval(mins=>v_interval))
  on conflict(user_id) do nothing;

  select * into w from app_private.yarnhub_gold_wallets
  where user_id=p_user_id for update;

  if w.next_available_at is not null and w.next_available_at>now() then
    return query select false,w.balance,w.next_available_at,
      greatest(1,ceil(extract(epoch from(w.next_available_at-now())))::integer);
    return;
  end if;

  update app_private.yarnhub_gold_wallets as wallet
  set balance=wallet.balance+v_amount,
      next_available_at=now()+make_interval(mins=>v_interval),
      updated_at=now()
  where wallet.user_id=p_user_id
  returning wallet.* into w;

  insert into app_private.yarnhub_gold_claims(user_id,amount)
  values(p_user_id,v_amount) returning id into claim_id;

  insert into app_private.yarnhub_wallet_transactions
    (user_id,currency,amount,transaction_type,source,source_key,balance_after,metadata)
  values(p_user_id,'gold_coins',v_amount,'claim','30-minute Gold Coin claim',
    'gold-claim-'||claim_id,w.balance,jsonb_build_object('claim_id',claim_id));

  insert into app_private.yarnhub_member_day_points(competition_date,user_id,gold_claim_points)
  values((now() at time zone 'Africa/Lagos')::date,p_user_id,2)
  on conflict(competition_date,user_id)
  do update set gold_claim_points=app_private.yarnhub_member_day_points.gold_claim_points+2,
                updated_at=now();

  return query select true,w.balance,w.next_available_at,0;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_cleanup_farm_news_and_history()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_cleanup_shouts()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  delete from app_private.yarnhub_shouts where expires_at <= now();
  delete from app_private.yarnhub_shout_daily_usage
  where local_date < (now() at time zone 'Africa/Lagos')::date - 35;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_cleanup_wallet_history()
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_deleted bigint;
begin
  delete from app_private.yarnhub_wallet_transactions
  where created_at < now() - interval '48 hours';
  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_clubs_award_club_of_week()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_today date := (now() at time zone 'Africa/Lagos')::date; v_week_start date := date_trunc('week',v_today)::date; v_club uuid; v_count integer;
begin
 if exists(select 1 from public.yarnhub_club_weekly_awards where week_start=v_week_start) then return; end if;
 select activity.club_id,sum(activity.n)::integer into v_club,v_count
 from (
   select t.club_id,count(*)::integer n from public.yarnhub_club_topics t
   where t.created_at >= (v_week_start::timestamp at time zone 'Africa/Lagos')
     and t.created_at < ((v_week_start+7)::timestamp at time zone 'Africa/Lagos')
   group by t.club_id
   union all
   select p.club_id,count(*)::integer n from public.yarnhub_club_posts p
   where p.created_at >= (v_week_start::timestamp at time zone 'Africa/Lagos')
     and p.created_at < ((v_week_start+7)::timestamp at time zone 'Africa/Lagos')
   group by p.club_id
 ) activity
 group by activity.club_id
 order by sum(activity.n) desc,activity.club_id
 limit 1;
 if v_club is not null and coalesce(v_count,0)>0 then
   insert into public.yarnhub_club_weekly_awards(week_start,club_id,qualifying_posts)
   values(v_week_start,v_club,v_count) on conflict(week_start) do nothing;
 end if;
end; $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_clubs_award_topic_of_day()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_day date := (now() at time zone 'Africa/Lagos')::date; v_topic uuid; v_creator uuid; v_club uuid; v_likes integer; v_wallet app_private.yarnhub_bonus_wallets%rowtype;
begin
 if exists(select 1 from public.yarnhub_club_topic_daily_awards where award_date=v_day) then return; end if;
 select t.id,t.author_id,t.club_id,count(l.user_id)::integer
 into v_topic,v_creator,v_club,v_likes
 from public.yarnhub_club_topics t
 join public.yarnhub_club_topic_likes l on l.topic_id=t.id and l.liked_at>now()-interval '23 hours'
 where (t.created_at at time zone 'Africa/Lagos')::date=v_day
 group by t.id,t.author_id,t.club_id
 order by count(l.user_id) desc,t.created_at asc,t.id asc
 limit 1;
 if v_topic is null or coalesce(v_likes,0)<1 then return; end if;
 insert into public.yarnhub_club_topic_daily_awards(award_date,topic_id,creator_id,club_id,active_likes,prize_credits)
 values(v_day,v_topic,v_creator,v_club,v_likes,10000) on conflict(award_date) do nothing;
 if not found then return; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,updated_at) values(v_creator,0,now()) on conflict(user_id) do nothing;
 select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=v_creator for update;
 update app_private.yarnhub_bonus_wallets set balance=balance+10000,updated_at=now() where user_id=v_creator;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
 values(v_creator,'credits',10000,'credit','topic_of_the_day','club-topic-day-'||v_day::text)
 on conflict(user_id,currency,source_key) do nothing;
end; $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_create_rank_progress()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app_private', 'pg_temp'
AS $function$
begin insert into public.yarnhub_member_rank_progress(user_id) values(new.id) on conflict(user_id) do nothing; return new; end $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_enforce_profile_design_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_count integer;
begin
  if new.user_id is null then
    raise exception 'A design owner is required.';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(new.user_id::text, 918273));

  if not app_private.yarnhub_has_active_profile_premium(new.user_id) then
    raise exception 'An active CL Premium membership is required.' using errcode='insufficient_privilege';
  end if;

  if tg_op = 'UPDATE' then
    select count(*) into v_count
    from public.profile_customization_designs
    where user_id = new.user_id and id <> old.id;
  else
    select count(*) into v_count
    from public.profile_customization_designs
    where user_id = new.user_id;
  end if;

  if v_count >= 5 then
    raise exception 'You can save a maximum of five profile designs. Delete an unused draft first.';
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_game_announce(p_room text, p_body text, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform set_config('yarnhub.allow_system_message','on',true);
 insert into public.game_room_messages(room_slug,author_name,body,is_system,system_kind)
 values(p_room,'YarnHub Bot',left(p_body,500),true,p_kind);
 perform set_config('yarnhub.allow_system_message','off',true);
end; $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_get_bonus_status(p_user_id uuid)
 RETURNS TABLE(balance bigint, next_available_at timestamp with time zone)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select w.balance,w.next_available_at
  from app_private.yarnhub_bonus_wallets w
  where w.user_id=p_user_id;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_grant_farm_starter_bonus()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not new.starter_bonus_granted then
    new.available_fp := coalesce(new.available_fp,0) + 1000;
    new.starter_bonus_granted := true;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_guard_frozen_yc_debit()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 if new.balance<old.balance and old.wallet_frozen then
  raise exception 'This YarnHub Coins wallet is frozen; YC spending and transfers are disabled';
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_guard_game_room_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prof record;
begin
 if new.is_system then
   if current_setting('yarnhub.allow_system_message',true) is distinct from 'on' then
     raise exception 'System messages are reserved for YarnHub';
   end if;
   new.user_id:=null; new.author_name:='YarnHub Bot';
   new.created_at:=now(); new.expires_at:=now()+interval '5 minutes';
   return new;
 end if;
 if new.user_id is distinct from auth.uid() then raise exception 'Invalid chat sender'; end if;
 select username,display_name into prof from public.profiles where id=auth.uid();
 new.author_name:=coalesce(prof.display_name,prof.username,'Member');
 new.created_at:=now(); new.expires_at:=now()+interval '5 minutes'; new.system_kind:=null;
 return new;
end; $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_has_active_profile_premium(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p_user_id is not null and exists(
   select 1 from app_private.yarnhub_vip_memberships vm
   where vm.user_id=p_user_id and (vm.expires_at is null or vm.expires_at>now())
 );
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_is_platform_owner()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select auth.uid() is not null and exists (
    select 1 from app_private.yarnhub_platform_roles r
    where r.user_id=auth.uid() and r.role='owner'
  );
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_is_profile_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select auth.uid() is not null and exists (
   select 1 from app_private.yarnhub_platform_roles r
   where r.user_id=auth.uid() and r.role in ('owner','admin')
 );
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_jackmate_add_system_bot(p_round_id uuid, p_bet integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  bot_id uuid;
  remaining_balance integer;
  card integer;
begin
  select id into bot_id from public.profiles where username='system_1';
  if bot_id is null then raise exception 'YarnHub System profile is missing'; end if;

  if exists(select 1 from app_private.yarnhub_game_players where round_id=p_round_id and user_id=bot_id) then
    return;
  end if;

  update app_private.yarnhub_bonus_wallets
     set balance=balance-p_bet,updated_at=now()
   where user_id=bot_id and balance>=p_bet
   returning balance into remaining_balance;

  if not found then
    raise exception 'YarnHub System does not have enough Credits to enter this round';
  end if;

  insert into app_private.yarnhub_wallet_transactions
    (user_id,currency,amount,transaction_type,source,source_key)
  values
    (bot_id,'credits',-p_bet,'bet','Jack n Mate System entry',p_round_id::text||'-system-bet');

  card:=floor(random()*100)::integer+1;
  insert into app_private.yarnhub_game_players(round_id,user_id,bet,cards)
  values(p_round_id,bot_id,p_bet,array[card]);
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_jackmate_settle(p_round_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  r app_private.yarnhub_game_rounds%rowtype;
  pot_total integer;
  best integer;
  winner_id uuid;
  winners uuid[];
  item record;
  names text;
begin
  select * into r from app_private.yarnhub_game_rounds where id=p_round_id for update;
  if not found or r.status<>'open' or now()<r.ends_at then return; end if;

  select coalesce(sum(bet+extra_bet),0) into pot_total
  from app_private.yarnhub_game_players where round_id=r.id;

  select max(card_value) into best
  from app_private.yarnhub_game_players p
  cross join lateral unnest(p.cards) as cards(card_value)
  where p.round_id=r.id;

  if best is null then
    for item in select user_id,bet,extra_bet from app_private.yarnhub_game_players where round_id=r.id loop
      update app_private.yarnhub_bonus_wallets
      set balance=balance+item.bet+item.extra_bet,updated_at=now()
      where user_id=item.user_id;
      insert into app_private.yarnhub_wallet_transactions
        (user_id,currency,amount,transaction_type,source,source_key)
      values(item.user_id,'credits',item.bet+item.extra_bet,'refund',
        'Jack n Mate - no cards',r.id::text||'-refund-'||item.user_id::text)
      on conflict(user_id,currency,source_key) do nothing;
    end loop;
    update app_private.yarnhub_game_rounds
    set status='settled',settled_at=now(),pot=0,winner_ids='{}'
    where id=r.id;
    perform app_private.yarnhub_game_announce('jack-n-mate',
      '⏱️ The game ended without any cards. All entry and card payments were returned.','game_result');
    return;
  end if;

  select p.user_id into winner_id
  from app_private.yarnhub_game_players p
  where p.round_id=r.id
    and (select max(card_value) from unnest(p.cards) as c(card_value))=best
  order by p.joined_at asc,p.user_id asc
  limit 1;
  winners:=array[winner_id];

  for item in select unnest(winners) as user_id loop
    update app_private.yarnhub_bonus_wallets
    set balance=balance+pot_total,updated_at=now()
    where user_id=item.user_id;
    insert into app_private.yarnhub_wallet_transactions
      (user_id,currency,amount,transaction_type,source,source_key)
    values(item.user_id,'credits',pot_total,'win','Jack n Mate prize',
      r.id::text||'-win-'||item.user_id::text)
    on conflict(user_id,currency,source_key) do nothing;
  end loop;

  update app_private.yarnhub_game_rounds
  set status='settled',settled_at=now(),pot=pot_total,winner_ids=winners
  where id=r.id;

  select case when pr.username='system_1' then 'YarnHub System'
              else coalesce(pr.display_name,pr.username) end
  into names
  from public.profiles pr where pr.id=winner_id;

  perform app_private.yarnhub_game_announce(
    'jack-n-mate',
    '🏆 JACK N MATE RESULT: '||coalesce(names,'A player')||
    ' won with the highest individual card ('||best::text||
    '). The first picker wins any tie. '||pot_total::text||' Credits paid out!',
    'game_result'
  );
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_owner_forum_autopost_run()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

CREATE OR REPLACE FUNCTION app_private.yarnhub_preserve_starter_cosmetic_owners()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if tg_table_name='profile_frame_catalog' then
  insert into public.member_profile_frame_ownership(user_id,frame_id,ownership_status,awarded_at,award_reason,awarded_by)
  select distinct eligible.user_id,new.id,'owned',now(),'Starter access preserved when the item was archived.',null
  from (
   select vm.user_id from app_private.yarnhub_vip_memberships vm where vm.expires_at is null or vm.expires_at>now()
   union
   select d.user_id from public.profile_customization_designs d where d.design_config->>'frame_id'=new.id::text
  ) eligible
  on conflict(user_id,frame_id) do nothing;
 else
  insert into public.member_profile_effect_ownership(user_id,effect_id,ownership_status,awarded_at,award_reason,awarded_by)
  select distinct eligible.user_id,new.id,'owned',now(),'Starter access preserved when the item was archived.',null
  from (
   select vm.user_id from app_private.yarnhub_vip_memberships vm where vm.expires_at is null or vm.expires_at>now()
   union
   select d.user_id from public.profile_customization_designs d
    where coalesce(d.design_config->'effect_ids','[]'::jsonb) ? new.id::text
  ) eligible
  on conflict(user_id,effect_id) do nothing;
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_prevent_cosmetic_history_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 raise exception 'Cosmetic award history is permanent and cannot be changed or deleted.' using errcode='insufficient_privilege';
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_prevent_economy_audit_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
 raise exception 'Economy administration audit records are append-only';
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_prevent_wallet_ledger_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  raise exception 'Wallet ledger entries are permanent; append a correcting transaction instead';
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_process_vip_renewals()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m record; price bigint; new_expiry timestamptz; w bigint; processed integer:=0; tx_key text;
begin
 for m in select * from app_private.yarnhub_vip_memberships
  where auto_renew=true and next_renewal_at is not null and next_renewal_at<=now()
  order by next_renewal_at for update skip locked
 loop
  price:=case m.plan_code when 'month_1' then 100 when 'month_3' then 250 when 'month_6' then 500 when 'year_1' then 800 else null end;
  if price is null then
   update app_private.yarnhub_vip_memberships set auto_renew=false,next_renewal_at=null,updated_at=now() where user_id=m.user_id;
   continue;
  end if;
  insert into app_private.yarnhub_gold_wallets(user_id,balance) values(m.user_id,0) on conflict(user_id) do nothing;
  select balance into w from app_private.yarnhub_gold_wallets where user_id=m.user_id for update;
  if w<price then
   update app_private.yarnhub_vip_memberships set auto_renew=false,next_renewal_at=null,updated_at=now() where user_id=m.user_id;
   insert into app_private.yarnhub_vip_events(actor_id,event_type,plan_code,gold_coins,details)
   values(m.user_id,'renewal_failed',m.plan_code,price,jsonb_build_object('reason','insufficient_gold_coins'));
  else
   update app_private.yarnhub_gold_wallets set balance=balance-price,updated_at=now() where user_id=m.user_id;
   tx_key:='vip-renewal-'||m.user_id::text||'-'||extract(epoch from m.next_renewal_at)::bigint::text;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
   values(m.user_id,'gold_coins',-price,'renewal','VIP automatic renewal',tx_key)
   on conflict(user_id,currency,source_key) do nothing;
   new_expiry:=m.next_renewal_at + case m.plan_code when 'month_1' then interval '30 days' when 'month_3' then interval '90 days' when 'month_6' then interval '180 days' when 'year_1' then interval '365 days' end;
   update app_private.yarnhub_vip_memberships set expires_at=new_expiry,next_renewal_at=new_expiry,updated_at=now() where user_id=m.user_id;
   insert into app_private.yarnhub_vip_events(actor_id,event_type,plan_code,gold_coins)
   values(m.user_id,'renewal',m.plan_code,price);
  end if;
  processed:=processed+1;
 end loop;
 return processed;
end; $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_protect_active_profile_design()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if exists(select 1 from public.profile_customization_state s
   where s.user_id=old.user_id and s.active_design_id=old.id) then
   raise exception 'The active public design cannot be edited or deleted directly. Save a separate draft, then activate it with confirmation.';
 end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_protect_platform_owner()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'DELETE' and old.role = 'owner' then
    raise exception 'The permanent YarnHub owner cannot be removed';
  end if;
  if tg_op = 'UPDATE' and old.role = 'owner' then
    raise exception 'The permanent YarnHub owner cannot be changed';
  end if;
  if tg_op = 'INSERT' and new.role = 'owner'
     and exists (select 1 from app_private.yarnhub_platform_roles where role = 'owner') then
    raise exception 'YarnHub already has its permanent owner';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_provider_cron_set_owner(p_secret text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_owner uuid;v_secret text;
begin
 select decrypted_secret into v_secret from vault.decrypted_secrets where name='yhbet_provider_cron_secret' limit 1;
 if v_secret is null or v_secret<>p_secret then raise exception 'Invalid scheduled provider credential' using errcode='insufficient_privilege'; end if;
 select owner_user_id into v_owner from app_private.yarnhub_football_provider_cron_config where id=true;
 if v_owner is null then raise exception 'Provider cron Owner identity is not configured'; end if;
 perform set_config('request.jwt.claim.sub',v_owner::text,true);
 perform set_config('request.jwt.claim.role','authenticated',true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',v_owner::text,'role','authenticated')::text,true);
 return v_owner;
end;$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_rank_forum_contribution()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app_private', 'pg_temp'
AS $function$
declare
  uid uuid;
  points integer;
begin
  if tg_table_name='forum_topics' then
    uid:=new.author_id;
    points:=3;
  else
    uid:=new.author_id;
    points:=1;
  end if;

  insert into public.yarnhub_member_rank_progress
    (user_id,lifetime_points,seasonal_points,forum_contributions)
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

CREATE OR REPLACE FUNCTION app_private.yarnhub_refresh_member_rank(p_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app_private', 'pg_temp'
AS $function$
declare
 p public.yarnhub_member_rank_progress%rowtype;
 target smallint;
 h public.yarnhub_rank_history%rowtype;
begin
 select * into p from public.yarnhub_member_rank_progress where user_id=p_user_id for update;
 if not found then return; end if;

 select coalesce(max(level),1) into target
 from public.yarnhub_rank_definitions
 where active_seconds_required<=p.active_seconds
   and lifetime_points_required<=p.lifetime_points
   and contributions_required<=p.forum_contributions;

 if target>p.current_rank then
   insert into public.yarnhub_rank_history(user_id,old_rank,new_rank,credit_reward,reward_status)
   values(p_user_id,p.current_rank,target,250,'pending')
   returning * into h;

   insert into app_private.yarnhub_bonus_wallets(user_id,balance,updated_at)
   values(p_user_id,250,now())
   on conflict(user_id) do update
     set balance=app_private.yarnhub_bonus_wallets.balance+250,updated_at=now();

   insert into app_private.yarnhub_wallet_transactions
     (user_id,currency,amount,transaction_type,source,source_key)
   values
     (p_user_id,'credits',250,'credit','rank_promotion','rank-promotion-'||h.id::text);

   update public.yarnhub_rank_history set reward_status='paid' where id=h.id;
   update public.yarnhub_member_rank_progress set current_rank=target,updated_at=now() where user_id=p_user_id;
 end if;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_remove_follows_on_block()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 delete from public.member_follows f
 where (f.follower_id=new.blocker_id and f.followed_id=new.blocked_id)
    or (f.follower_id=new.blocked_id and f.followed_id=new.blocker_id);
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_settle_member_day(p_competition_date date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; awarded integer:=0; inserted_count integer;
begin
 for r in
  select p.user_id,row_number() over(order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id)::integer as place
  from app_private.yarnhub_member_day_points p
  where p.competition_date=p_competition_date and p.user_id<>(select id from public.profiles where username='system_1')
  order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id limit 10
 loop
  insert into app_private.yarnhub_member_day_awards(competition_date,user_id,rank,credits,gold_coins)
  values(p_competition_date,r.user_id,r.place,
   case r.place when 1 then 100000 when 2 then 50000 when 3 then 25000 when 4 then 15000 when 5 then 10000
    when 6 then 7500 when 7 then 5000 when 8 then 3000 when 9 then 2000 else 1000 end,
   case r.place when 1 then 50 when 2 then 20 when 3 then 10 when 4 then 5 when 5 then 3 when 6 then 2 when 7 then 1 else 0 end)
  on conflict do nothing;
  get diagnostics inserted_count=row_count;
  if inserted_count=1 then
   update app_private.yarnhub_bonus_wallets set balance=balance+(select a.credits::integer from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id),
    updated_at=now() where user_id=r.user_id;
   if not found then insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at)
    select r.user_id,a.credits::integer,now()+interval '30 minutes' from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id; end if;
   update app_private.yarnhub_gold_wallets set balance=balance+(select a.gold_coins from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id),
    updated_at=now() where user_id=r.user_id;
   if not found then insert into app_private.yarnhub_gold_wallets(user_id,balance,next_available_at)
    select r.user_id,a.gold_coins,now()+interval '30 minutes' from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id; end if;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
    select r.user_id,'credits',a.credits,'award','Member of the Day','member-day-'||p_competition_date||'-credits'
    from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id;
   insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
    select r.user_id,'gold_coins',a.gold_coins,'award','Member of the Day','member-day-'||p_competition_date||'-gold'
    from app_private.yarnhub_member_day_awards a where a.competition_date=p_competition_date and a.user_id=r.user_id and a.gold_coins>0;
   awarded:=awarded+1;
  end if;
 end loop;
 return awarded;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_achievement(p_user_id uuid, p_message text, p_event_key text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare sys_id uuid; new_shout_id bigint;
begin
 select id into sys_id from public.profiles where username='system_1';
 if sys_id is null or p_user_id is null or p_user_id=sys_id then return; end if;
 insert into app_private.yarnhub_shout_achievement_events(event_key) values(p_event_key) on conflict do nothing;
 if not found then return; end if;
 insert into app_private.yarnhub_shouts(user_id,content) values(sys_id,p_message) returning id into new_shout_id;
 update app_private.yarnhub_shout_achievement_events set shout_id=new_shout_id where event_key=p_event_key;
 insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message)
 values(p_user_id,sys_id,new_shout_id,'achievement','YarnHub posted an achievement about you.');
end $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_comment_tag_notifications()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_owner uuid;
 v_parent_author uuid;
 v_author_name text;
begin
 select s.user_id into v_owner
 from app_private.yarnhub_shouts s where s.id=new.shout_id;

 select c.user_id into v_parent_author
 from app_private.yarnhub_shout_comments c
 where c.id=new.parent_comment_id;

 select coalesce(p.display_name,p.username,'A YarnHub member')
 into v_author_name
 from public.profiles p where p.id=new.user_id;

 with recipients as (
  select v_owner as recipient_id,false as is_tag,false as is_parent
  union
  select c.user_id,false,(c.user_id=v_parent_author)
  from app_private.yarnhub_shout_comments c
  where c.shout_id=new.shout_id and c.id<>new.id
  union
  select p.id,true,false
  from regexp_matches(new.content,'(^|[^a-zA-Z0-9_])@([a-zA-Z0-9_]{2,30})','g') as m
  join public.profiles p on lower(p.username)=lower(m[2])
 ), dedup as (
  select recipient_id,bool_or(is_tag) as is_tag,bool_or(is_parent) as is_parent
  from recipients
  where recipient_id is not null and recipient_id<>new.user_id
  group by recipient_id
 )
 insert into app_private.yarnhub_shout_notifications
  (recipient_id,actor_id,shout_id,comment_id,notification_type,message)
 select d.recipient_id,new.user_id,new.shout_id,new.id,
  case when d.is_tag then 'tag' when d.is_parent then 'reply' else 'comment' end,
  case when d.is_tag then v_author_name||' tagged you in a comment.'
       when d.is_parent then v_author_name||' replied to your comment.'
       when d.recipient_id=v_owner then v_author_name||' commented on your Shout.'
       else v_author_name||' commented on a Shout conversation you joined.' end
 from dedup d;

 return new;
end
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_game_winner_announcement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare winner uuid; uname text; dname text; game_label text;
begin
 if new.status='settled' and old.status is distinct from new.status and coalesce(array_length(new.winner_ids,1),0)>0 then
  game_label:=case new.game_code when 'jack-n-mate' then 'Jack n Mate' else replace(initcap(new.game_code),'-',' ') end;
  foreach winner in array new.winner_ids loop
   select username,coalesce(display_name,username) into uname,dname from public.profiles where id=winner;
   if uname is not null then
    perform app_private.yarnhub_shout_achievement(winner,'🎉 Congratulations @'||uname||' ('||dname||') — winner of a YarnHub '||game_label||' round!','game-'||new.id::text||'-'||winner::text);
   end if;
  end loop;
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_handle_tags()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 m record;
 vip_author boolean;
 shout_owner uuid;
begin
 if new.user_id=(select id from public.profiles where username='system_1') then
  return new;
 end if;

 if new.content ~* '(^|[^a-z0-9_])@[a-z0-9_]{2,30}' then
   select exists(
     select 1 from app_private.yarnhub_vip_memberships v
     where v.user_id=new.user_id
       and (v.expires_at is null or v.expires_at>now())
   ) into vip_author;

   if not vip_author then
     raise exception 'Only active VIP members can tag people in Shouts or comments.';
   end if;

   if tg_table_name='yarnhub_shout_comments' then
     select s.user_id into shout_owner
     from app_private.yarnhub_shouts s
     where s.id=new.shout_id and s.expires_at>now();

     if shout_owner is null or shout_owner<>new.user_id then
       raise exception 'Only the person who posted this Shout can tag members in it.';
     end if;
   end if;
 end if;
 return new;
end
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_member_day_announcement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  uname text;
  dname text;
begin
  if new.rank <> 1 then
    return new;
  end if;

  select username, coalesce(display_name, username)
    into uname, dname
  from public.profiles
  where id = new.user_id;

  if uname is not null then
    perform app_private.yarnhub_shout_achievement(
      new.user_id,
      '🏆 YARNHUB DAILY CHAMPION 🏆' || E'\n\n' ||
      '🎉 Congratulations @' || uname || ' (' || dname || ')!' || E'\n' ||
      'You are our Member of the Day! Your activity and contribution have earned you today’s crown.' || E'\n\n' ||
      '👑 You are the pride of YarnHub!' || E'\n' ||
      'YarnHub — More than a community.',
      'member-day-' || new.competition_date::text
    );
  end if;

  return new;
end
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_notify_tags()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare tag text; target uuid; author_name text; source_shout bigint; msg text;
begin
 select coalesce(p.display_name,p.username) into author_name from public.profiles p where p.id=new.user_id;
 source_shout:=new.id;
 for tag in select distinct lower((x.parts)[1]) from regexp_matches(new.content,'@([a-zA-Z0-9_]{2,30})','g') as x(parts)
 loop
   select p.id into target from public.profiles p where lower(p.username)=tag limit 1;
   if target is not null and target<>new.user_id then
     insert into app_private.yarnhub_shout_notifications(recipient_id,actor_id,shout_id,notification_type,message)
     values(target,new.user_id,source_shout,'tag',author_name||' tagged you in a Shout.');
   end if;
 end loop;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_staff_announcement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uname text; dname text; role_label text;
begin
 if new.action in ('assign','appointed','promote') and new.new_role is not null then
  select username,coalesce(display_name,username) into uname,dname from public.profiles where id=new.target_user_id;
  role_label:=initcap(replace(new.new_role,'_',' '));
  if uname is not null then
   perform app_private.yarnhub_shout_achievement(new.target_user_id,'⭐ Congratulations @'||uname||' ('||dname||') on the new YarnHub role: '||role_label||'!','staff-role-'||new.id::text);
  end if;
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_shout_vip_announcement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_start_bonus_wait(p_user_id uuid, p_is_logout boolean DEFAULT false)
 RETURNS TABLE(balance bigint, next_available_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if p_user_id is null then raise exception 'A member account is required'; end if;

  insert into app_private.yarnhub_bonus_wallets as bw
    (user_id,balance,next_available_at,last_logout_at,updated_at)
  values(p_user_id,0,
    case when p_is_logout then now() else now()+interval '30 minutes' end,
    case when p_is_logout then now() else null end,now())
  on conflict(user_id) do update set
    next_available_at=case when p_is_logout then now() else now()+interval '30 minutes' end,
    last_logout_at=case when p_is_logout then now() else null end,
    updated_at=now();

  insert into app_private.yarnhub_gold_wallets as gw
    (user_id,balance,next_available_at,last_logout_at,updated_at)
  values(p_user_id,0,
    case when p_is_logout then now() else now()+interval '30 minutes' end,
    case when p_is_logout then now() else null end,now())
  on conflict(user_id) do update set
    next_available_at=case when p_is_logout then now() else now()+interval '30 minutes' end,
    last_logout_at=case when p_is_logout then now() else null end,
    updated_at=now();

  return query select bw.balance,bw.next_available_at
  from app_private.yarnhub_bonus_wallets bw where bw.user_id=p_user_id;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_sync_permanent_crop_unlocks()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  insert into app_private.yarnhub_farm_crop_unlocks
    (farm_id,user_id,crop_key,unlocked_at_level,unlock_source)
  select new.id,new.user_id,c.crop_key,new.level,'farm_level'
  from public.yarnhub_farm_crop_catalog c
  where c.active = true
    and c.unlock_level <= new.level
  on conflict (farm_id,crop_key) do nothing;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_sync_public_nickname()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$ begin new.display_name:=new.username; return new; end; $function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_validate_profile_design_config()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_id text;
 v_background_preset text;
 v_background_asset_id text;
begin
 if coalesce(new.design_config->>'layout','classic') not in ('classic','compact','expanded') then raise exception 'Invalid profile layout.'; end if;
 if new.design_config ? 'accent_color' and (new.design_config->>'accent_color') !~ '^#[0-9A-Fa-f]{6}$' then raise exception 'Invalid accent colour.'; end if;

 v_background_preset := nullif(new.design_config->>'background_preset','');
 v_background_asset_id := nullif(new.design_config->>'background_asset_id','');
 if v_background_preset is not null and v_background_preset not in ('emerald','royal_gold','forest','midnight') then
   raise exception 'Invalid background preset.';
 end if;
 if v_background_preset is null and v_background_asset_id is null then
   raise exception 'Choose a background preset or upload a personal background.';
 end if;

 if new.design_config ? 'cover_position' and coalesce(new.design_config->>'cover_position','') not in ('center','top','bottom') then raise exception 'Invalid cover position.'; end if;
 foreach v_id in array array[
  nullif(new.design_config->>'frame_id',''),
  v_background_asset_id,
  nullif(new.design_config->>'cover_asset_id','')
 ] loop
  if v_id is not null then perform v_id::uuid; end if;
 end loop;
 if new.design_config ? 'effect_ids' then
  if jsonb_typeof(new.design_config->'effect_ids')<>'array' then raise exception 'Effect selections must be a list.'; end if;
  if jsonb_array_length(new.design_config->'effect_ids')>5 then raise exception 'A maximum of five effects can be selected.'; end if;
  for v_id in select value from jsonb_array_elements_text(new.design_config->'effect_ids') loop
   perform v_id::uuid;
  end loop;
 end if;
 return new;
end;
$function$;

-- Match source callable roles; private routines are not PUBLIC by default.
DO $revoke$ DECLARE r record; BEGIN FOR r IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='app_private' AND p.proname = ANY(ARRAY['forum_can_read_topic','forum_reply_activity','forum_reply_like_notification','forum_topic_like_notification','guard_forum_reply_insert','guard_forum_topic_insert','guard_forum_topic_update','handle_new_yarnhub_user','is_forum_admin','is_forum_moderator','sync_yarnhub_birthday_event','yarnhub_are_friends','yarnhub_award_after_farm_progress','yarnhub_award_after_farm_sale','yarnhub_award_farm_achievement','yarnhub_can_message','yarnhub_can_read_profile_guestbook','yarnhub_claim_bonus','yarnhub_claim_gold','yarnhub_cleanup_farm_news_and_history','yarnhub_cleanup_shouts','yarnhub_cleanup_wallet_history','yarnhub_clubs_award_club_of_week','yarnhub_clubs_award_topic_of_day','yarnhub_create_rank_progress','yarnhub_enforce_profile_design_limit','yarnhub_game_announce','yarnhub_get_bonus_status','yarnhub_grant_farm_starter_bonus','yarnhub_guard_frozen_yc_debit','yarnhub_guard_game_room_message','yarnhub_has_active_profile_premium','yarnhub_is_platform_owner','yarnhub_is_profile_admin','yarnhub_jackmate_add_system_bot','yarnhub_jackmate_settle','yarnhub_owner_forum_autopost_run','yarnhub_preserve_starter_cosmetic_owners','yarnhub_prevent_cosmetic_history_mutation','yarnhub_prevent_economy_audit_mutation','yarnhub_prevent_wallet_ledger_mutation','yarnhub_process_vip_renewals','yarnhub_protect_active_profile_design','yarnhub_protect_platform_owner','yarnhub_provider_cron_set_owner','yarnhub_rank_forum_contribution','yarnhub_refresh_member_rank','yarnhub_remove_follows_on_block','yarnhub_settle_member_day','yarnhub_shout_achievement','yarnhub_shout_comment_tag_notifications','yarnhub_shout_game_winner_announcement','yarnhub_shout_handle_tags','yarnhub_shout_member_day_announcement','yarnhub_shout_notify_tags','yarnhub_shout_staff_announcement','yarnhub_shout_vip_announcement','yarnhub_start_bonus_wait','yarnhub_sync_permanent_crop_unlocks','yarnhub_sync_public_nickname','yarnhub_validate_profile_design_config']) LOOP EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated',r.sig); END LOOP; END $revoke$;
GRANT EXECUTE ON FUNCTION app_private.forum_can_read_topic(uuid) TO anon;
GRANT EXECUTE ON FUNCTION app_private.forum_can_read_topic(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION app_private.is_forum_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION app_private.is_forum_moderator(uuid) TO anon;
GRANT EXECUTE ON FUNCTION app_private.is_forum_moderator(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION app_private.yarnhub_can_message(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION app_private.yarnhub_can_read_profile_guestbook(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION app_private.yarnhub_has_active_profile_premium(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION app_private.yarnhub_is_platform_owner() TO authenticated;
GRANT EXECUTE ON FUNCTION app_private.yarnhub_is_profile_admin() TO authenticated;
