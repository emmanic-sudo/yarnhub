-- YarnHub core application routines and triggers ported from Supabase.
-- Source definitions are preserved verbatim. Apply after 0004_public_rls_policies.sql.
-- Reviewed functions retain their original SECURITY DEFINER and search_path settings.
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

-- Trigger wiring: core forum, rank, farm, wallet, profile and birthday workflows.
CREATE TRIGGER sync_yarnhub_birthday_event AFTER INSERT OR UPDATE OF birthday ON app_private.profile_details FOR EACH ROW EXECUTE FUNCTION app_private.sync_yarnhub_birthday_event();

CREATE TRIGGER yarnhub_frozen_yc_debit_guard BEFORE UPDATE OF balance ON app_private.yarnhub_bonus_wallets FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_guard_frozen_yc_debit();

CREATE TRIGGER yarnhub_farm_achievement_after_sale AFTER INSERT ON app_private.yarnhub_farm_harvest_sales FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_award_after_farm_sale();

CREATE TRIGGER yarnhub_wallet_ledger_immutable BEFORE DELETE OR UPDATE ON app_private.yarnhub_wallet_transactions FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_prevent_wallet_ledger_mutation();

CREATE TRIGGER forum_reply_activity_trigger AFTER INSERT OR DELETE ON public.forum_replies FOR EACH ROW EXECUTE FUNCTION app_private.forum_reply_activity();

CREATE TRIGGER forum_reply_insert_guard BEFORE INSERT ON public.forum_replies FOR EACH ROW EXECUTE FUNCTION app_private.guard_forum_reply_insert();

CREATE TRIGGER yarnhub_rank_reply_insert AFTER INSERT ON public.forum_replies FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_rank_forum_contribution();

CREATE TRIGGER forum_reply_like_notification_trigger AFTER INSERT ON public.forum_reply_likes FOR EACH ROW EXECUTE FUNCTION app_private.forum_reply_like_notification();

CREATE TRIGGER forum_topic_like_notification_trigger AFTER INSERT ON public.forum_topic_likes FOR EACH ROW EXECUTE FUNCTION app_private.forum_topic_like_notification();

CREATE TRIGGER forum_topic_insert_guard BEFORE INSERT ON public.forum_topics FOR EACH ROW EXECUTE FUNCTION app_private.guard_forum_topic_insert();

CREATE TRIGGER forum_topic_update_guard BEFORE UPDATE ON public.forum_topics FOR EACH ROW EXECUTE FUNCTION app_private.guard_forum_topic_update();

CREATE TRIGGER yarnhub_rank_topic_insert AFTER INSERT ON public.forum_topics FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_rank_forum_contribution();

CREATE TRIGGER profile_customization_designs_limit BEFORE INSERT OR UPDATE OF user_id ON public.profile_customization_designs FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_enforce_profile_design_limit();

CREATE TRIGGER yarnhub_protect_active_profile_design_update BEFORE DELETE OR UPDATE ON public.profile_customization_designs FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_protect_active_profile_design();

CREATE TRIGGER yarnhub_validate_profile_design_config BEFORE INSERT OR UPDATE ON public.profile_customization_designs FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_validate_profile_design_config();

CREATE TRIGGER yarnhub_create_rank_progress AFTER INSERT ON public.profiles FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_create_rank_progress();

CREATE TRIGGER yarnhub_farm_achievement_after_progress AFTER INSERT OR UPDATE OF level, lifetime_fp ON public.yarnhub_farms FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_award_after_farm_progress();

CREATE TRIGGER yarnhub_farm_starter_bonus BEFORE INSERT ON public.yarnhub_farms FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_grant_farm_starter_bonus();

-- SECURITY: Supabase exposed only explicitly granted routines. PostgreSQL grants
-- EXECUTE to PUBLIC by default, so close that default for these private routines.
DO $revoke_private_routines$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS signature
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='app_private'
      AND p.proname = ANY (ARRAY[
        'forum_reply_activity','forum_reply_like_notification','forum_topic_like_notification',
        'guard_forum_reply_insert','guard_forum_topic_insert','guard_forum_topic_update',
        'sync_yarnhub_birthday_event','yarnhub_award_after_farm_progress',
        'yarnhub_award_after_farm_sale','yarnhub_award_farm_achievement',
        'yarnhub_claim_bonus','yarnhub_claim_gold','yarnhub_cleanup_farm_news_and_history',
        'yarnhub_cleanup_shouts','yarnhub_cleanup_wallet_history',
        'yarnhub_clubs_award_club_of_week','yarnhub_clubs_award_topic_of_day',
        'yarnhub_create_rank_progress','yarnhub_enforce_profile_design_limit',
        'yarnhub_grant_farm_starter_bonus','yarnhub_guard_frozen_yc_debit',
        'yarnhub_guard_game_room_message','yarnhub_preserve_starter_cosmetic_owners',
        'yarnhub_prevent_cosmetic_history_mutation','yarnhub_prevent_economy_audit_mutation',
        'yarnhub_prevent_wallet_ledger_mutation','yarnhub_rank_forum_contribution',
        'yarnhub_refresh_member_rank','yarnhub_remove_follows_on_block',
        'yarnhub_sync_permanent_crop_unlocks','yarnhub_sync_public_nickname',
        'yarnhub_validate_profile_design_config','yarnhub_protect_platform_owner',
        'yarnhub_protect_active_profile_design'
      ])
  LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.signature);
  END LOOP;
END
$revoke_private_routines$;

-- This helper was explicitly callable by authenticated users in the source.
GRANT EXECUTE ON FUNCTION app_private.yarnhub_can_message(uuid,uuid) TO authenticated;
