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
$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_get_member_profile(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_viewer uuid:=auth.uid();
 v_member public.profiles%rowtype;
 v_details public.member_profile_details%rowtype;
 v_settings jsonb;
 v_result_details jsonb:='{}'::jsonb;
 v_key text;
 v_visibility text;
 v_is_friend boolean:=false;
 v_is_vip boolean:=false;
 v_trial_expires timestamptz;
 v_trial_active boolean:=false;
 v_allowed boolean;
 v_is_owner boolean:=false;
 v_platform_role text;
begin
 select * into v_member from public.profiles where lower(username)=lower(trim(p_username)) limit 1;
 if not found then return null; end if;
 if v_member.id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid
    and not coalesce(app_private.yarnhub_is_platform_owner(),false) then
   return jsonb_build_object('private_account',true,'message','Private Account — This account is reserved for YarnHub Owner use.');
 end if;
 v_is_owner:=coalesce(v_viewer=v_member.id,false);
 select role into v_platform_role from app_private.yarnhub_platform_roles where user_id=v_member.id;
 select * into v_details from public.member_profile_details where user_id=v_member.id;
 select field_visibility into v_settings from public.member_profile_privacy where user_id=v_member.id;
 if v_settings is null then v_settings:='{"real_name":"private","city":"private","mood":"public","motto":"public","signature":"public","likes_text":"public","dislikes_text":"public","good_habits":"private","bad_habits":"private","music":"public","sport":"public","profession":"members","about_me":"public"}'::jsonb; end if;
 if v_viewer is not null and v_viewer<>v_member.id then
  select exists(select 1 from public.friend_requests fr where fr.status='accepted' and ((fr.requester_id=v_viewer and fr.recipient_id=v_member.id) or (fr.requester_id=v_member.id and fr.recipient_id=v_viewer))) into v_is_friend;
 end if;
 select exists(select 1 from app_private.yarnhub_vip_memberships vm where vm.user_id=v_member.id and (vm.expires_at is null or vm.expires_at>now())) into v_is_vip;
 select u.created_at+interval '10 minutes' into v_trial_expires from auth.users u where u.id=v_member.id;
 v_trial_active:=v_trial_expires is not null and now()<v_trial_expires;
 for v_key in select unnest(array['real_name','city','mood','motto','signature','likes_text','dislikes_text','good_habits','bad_habits','music','sport','profession','about_me']) loop
  v_visibility:=coalesce(v_settings->>v_key,case when v_key='signature' then 'public' else 'private' end);
  v_allowed:=case when v_is_owner then true when v_visibility='public' then true when v_visibility='members' then v_viewer is not null when v_visibility='friends' then v_viewer is not null and v_is_friend else false end;
  if v_allowed then v_result_details:=v_result_details||jsonb_build_object(v_key,to_jsonb(v_details)->v_key); end if;
 end loop;
 return jsonb_build_object('profile',jsonb_build_object('id',v_member.id,'member_number',v_member.member_number,'username',v_member.username,'display_name',v_member.username,'country',v_member.country,'bio',v_member.bio,'avatar_url',v_member.avatar_url,'created_at',v_member.created_at,'platform_role',v_platform_role),
 'details',v_result_details,'is_owner',v_is_owner,'is_friend',v_is_friend,'is_vip',v_is_vip,'trial_active',v_trial_active,'trial_expires_at',v_trial_expires,'can_manage_vip_privacy',(v_is_vip or v_trial_active),'privacy_settings',case when v_is_owner then v_settings else null end);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_get_profile_wallet_presence(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 v_uid uuid:=auth.uid();
 v_member_id uuid;
 v_credits bigint:=0;
 v_gold bigint:=0;
 v_last_seen timestamptz;
begin
 if v_uid is null then raise exception 'Sign in required'; end if;
 select p.id into v_member_id from public.profiles p where lower(p.username)=lower(trim(p_username)) limit 1;
 if v_member_id is null then return null; end if;
 if v_member_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid
    and not coalesce(app_private.yarnhub_is_platform_owner(),false) then
   return jsonb_build_object('private_account',true,'message','Private Account — This account is reserved for YarnHub Owner use.');
 end if;
 select coalesce(w.balance,0)::bigint into v_credits from (select 1) seed left join app_private.yarnhub_bonus_wallets w on w.user_id=v_member_id;
 select coalesce(w.balance,0)::bigint into v_gold from (select 1) seed left join app_private.yarnhub_gold_wallets w on w.user_id=v_member_id;
 select rp.last_heartbeat_at into v_last_seen from public.yarnhub_member_rank_progress rp where rp.user_id=v_member_id;
 return jsonb_build_object('credits',v_credits,'gold_coins',v_gold,'last_seen_at',v_last_seen,'is_online',coalesce(v_last_seen>=now()-interval '90 seconds',false));
end;
$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_list_staff_members()
 RETURNS TABLE(user_id uuid, username text, display_name text, country text, avatar_url text, staff_roles text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p.id,p.username,p.display_name,p.country,p.avatar_url,
        string_agg(distinct s.staff_role,', ' order by s.staff_role) as staff_roles
 from (
   select r.user_id,r.role as staff_role from app_private.forum_staff_roles r
   union
   select r.user_id,r.role as staff_role from app_private.yarnhub_platform_roles r
 ) s
 join public.profiles p on p.id=s.user_id
 where auth.uid() is not null
   and (p.id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or app_private.yarnhub_is_platform_owner())
 group by p.id,p.username,p.display_name,p.country,p.avatar_url
 order by lower(coalesce(p.display_name,p.username))
$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_list_vip_members()
 RETURNS TABLE(user_id uuid, username text, display_name text, country text, avatar_url text, plan_code text, expires_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select p.id,p.username,p.display_name,p.country,p.avatar_url,m.plan_code,m.expires_at
 from app_private.yarnhub_vip_memberships m
 join public.profiles p on p.id=m.user_id
 where auth.uid() is not null
   and (m.expires_at is null or m.expires_at>now())
   and (p.id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or app_private.yarnhub_is_platform_owner())
 order by (m.expires_at is null) desc,m.expires_at desc nulls first,lower(coalesce(p.display_name,p.username))
$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_send_member_currency(p_recipient_username text, p_currency text, p_amount bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_sender uuid := auth.uid();
  v_recipient uuid;
  v_sender_rank smallint;
  v_sender_created timestamptz;
  v_sender_balance bigint;
  v_recipient_balance bigint;
  v_daily_total bigint;
  v_transfer_id uuid;
  v_per_tx bigint;
  v_daily bigint;
  v_currency text := lower(trim(p_currency));
begin
  if v_sender is null then raise exception 'Please sign in to transfer'; end if;
  if v_currency not in ('credits','gold_coins') then raise exception 'Choose Credits or Gold Coins'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Enter a valid amount'; end if;

  if v_currency='credits' then
    v_per_tx:=25000; v_daily:=50000;
  else
    v_per_tx:=5; v_daily:=10;
  end if;
  if p_amount>v_per_tx then raise exception 'This transfer exceeds the per-transfer limit'; end if;

  select p.id,p.created_at into v_recipient,v_sender_created
  from public.profiles p
  where lower(p.username)=lower(trim(p_recipient_username))
  limit 1;
  if v_recipient is null then raise exception 'YarnHub member not found'; end if;
  if v_recipient='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and not app_private.yarnhub_is_platform_owner() then raise exception 'Private account'; end if;
  if v_recipient=v_sender then raise exception 'You cannot transfer to your own account'; end if;

  select created_at into v_sender_created from public.profiles where id=v_sender;
  if v_sender_created is null or v_sender_created > now()-interval '7 days' then
    raise exception 'Transfers unlock after your account is at least 7 days old';
  end if;

  select current_rank into v_sender_rank
  from public.yarnhub_member_rank_progress
  where user_id=v_sender;
  if coalesce(v_sender_rank,1)<4 then raise exception 'Transfers unlock at Active Member (Rank 4)'; end if;

  if v_currency='credits' then
    perform 1 from app_private.yarnhub_bonus_wallets
    where user_id in (v_sender,v_recipient) order by user_id for update;
    select balance::bigint into v_sender_balance from app_private.yarnhub_bonus_wallets where user_id=v_sender;
    select balance::bigint into v_recipient_balance from app_private.yarnhub_bonus_wallets where user_id=v_recipient;
  else
    perform 1 from app_private.yarnhub_gold_wallets
    where user_id in (v_sender,v_recipient) order by user_id for update;
    select balance into v_sender_balance from app_private.yarnhub_gold_wallets where user_id=v_sender;
    select balance into v_recipient_balance from app_private.yarnhub_gold_wallets where user_id=v_recipient;
  end if;
  if v_sender_balance is null then raise exception 'Your wallet is not ready'; end if;
  if v_recipient_balance is null then raise exception 'Recipient wallet is not ready'; end if;
  if v_sender_balance<p_amount then raise exception 'Insufficient wallet balance'; end if;

  select coalesce(sum(amount),0) into v_daily_total
  from app_private.yarnhub_member_transfers
  where sender_id=v_sender and currency=v_currency
    and created_at >= date_trunc('day',now());
  if v_daily_total+p_amount>v_daily then
    raise exception 'You have reached your daily transfer limit';
  end if;

  if v_currency='credits' then
    update app_private.yarnhub_bonus_wallets set balance=balance-p_amount,updated_at=now() where user_id=v_sender;
    update app_private.yarnhub_bonus_wallets set balance=balance+p_amount,updated_at=now() where user_id=v_recipient;
  else
    update app_private.yarnhub_gold_wallets set balance=balance-p_amount,updated_at=now() where user_id=v_sender;
    update app_private.yarnhub_gold_wallets set balance=balance+p_amount,updated_at=now() where user_id=v_recipient;
  end if;

  insert into app_private.yarnhub_member_transfers(sender_id,recipient_id,currency,amount)
  values(v_sender,v_recipient,v_currency,p_amount) returning id into v_transfer_id;

  insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key)
  values
    (v_sender,v_currency,-p_amount,'transfer_sent','member_transfer',v_transfer_id::text||':sent'),
    (v_recipient,v_currency,p_amount,'transfer_received','member_transfer',v_transfer_id::text||':received');

  return jsonb_build_object('success',true,'transfer_id',v_transfer_id,'currency',v_currency,
    'amount',p_amount,'recipient_username',lower(trim(p_recipient_username)));
end
$function$
;

CREATE OR REPLACE FUNCTION public.yarnhub_guard_friend_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if not app_private.yarnhub_is_platform_owner() and (new.requester_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or new.recipient_id='366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) then
    raise exception 'Private account';
  end if;
  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid() or new.status <> 'pending' then
      raise exception 'You can only send a friend request from your own account.';
    end if;
    if exists (
      select 1 from public.friend_requests fr
      where fr.status in ('pending','accepted')
        and ((fr.requester_id = new.requester_id and fr.recipient_id = new.recipient_id)
          or (fr.requester_id = new.recipient_id and fr.recipient_id = new.requester_id))
    ) then
      raise exception 'A friend request already exists or you are already friends.';
    end if;
    return new;
  end if;

  if new.requester_id <> old.requester_id or new.recipient_id <> old.recipient_id
     or new.created_at <> old.created_at then
    raise exception 'Friend request participants cannot be changed.';
  end if;
  if old.status <> 'pending' then
    raise exception 'This friend request has already been handled.';
  end if;
  if new.status in ('accepted','declined') and auth.uid() <> old.recipient_id then
    raise exception 'Only the recipient can respond to this request.';
  end if;
  if new.status = 'cancelled' and auth.uid() <> old.requester_id then
    raise exception 'Only the sender can cancel this request.';
  end if;
  if new.status not in ('accepted','declined','cancelled') then
    raise exception 'Invalid friend request action.';
  end if;
  new.updated_at := now();
  return new;
end;
$function$
;

grant usage on schema app_private to anon,authenticated;
revoke all on function app_private.yarnhub_is_platform_owner() from public;
grant execute on function app_private.yarnhub_is_platform_owner() to anon,authenticated;
drop policy if exists "Public profiles are viewable by everyone" on public.profiles;
drop policy if exists "Public profiles are viewable except private system account" on public.profiles;
create policy "Public profiles are viewable except private system account" on public.profiles for select to anon,authenticated
using (id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or (select app_private.yarnhub_is_platform_owner()));

drop policy if exists "conversation members can view" on public.conversations;
create policy "conversation members can view" on public.conversations for select to authenticated
using ((auth.uid()=user_one or auth.uid()=user_two) and ((user_one<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and user_two<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) or app_private.yarnhub_is_platform_owner()));
drop policy if exists "conversation members can update last activity" on public.conversations;
create policy "conversation members can update last activity" on public.conversations for update to authenticated
using ((auth.uid()=user_one or auth.uid()=user_two) and ((user_one<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and user_two<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) or app_private.yarnhub_is_platform_owner()))
with check ((auth.uid()=user_one or auth.uid()=user_two) and ((user_one<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and user_two<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) or app_private.yarnhub_is_platform_owner()));
drop policy if exists "members can start conversations" on public.conversations;
create policy "members can start conversations" on public.conversations for insert to authenticated
with check (created_by=auth.uid() and user_one=auth.uid() and user_two<>auth.uid() and (user_two<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or app_private.yarnhub_is_platform_owner()));
drop policy if exists "Members can send friend requests" on public.friend_requests;
create policy "Members can send friend requests" on public.friend_requests for insert to authenticated
with check (requester_id=auth.uid() and requester_id<>recipient_id and status='pending' and (recipient_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or app_private.yarnhub_is_platform_owner()) and (requester_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid or app_private.yarnhub_is_platform_owner()));
drop policy if exists "Members can view their own friend requests" on public.friend_requests;
create policy "Members can view their own friend requests" on public.friend_requests for select to authenticated
using ((requester_id=auth.uid() or recipient_id=auth.uid()) and ((requester_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and recipient_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) or app_private.yarnhub_is_platform_owner()));
drop policy if exists "Participants can respond to friend requests" on public.friend_requests;
create policy "Participants can respond to friend requests" on public.friend_requests for update to authenticated
using ((requester_id=auth.uid() or recipient_id=auth.uid()) and ((requester_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and recipient_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) or app_private.yarnhub_is_platform_owner()))
with check ((requester_id=auth.uid() or recipient_id=auth.uid()) and status in ('accepted','declined','cancelled') and ((requester_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and recipient_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) or app_private.yarnhub_is_platform_owner()));
drop policy if exists "Members can remove accepted friendships" on public.friend_requests;
create policy "Members can remove accepted friendships" on public.friend_requests for delete to authenticated
using ((requester_id=auth.uid() or recipient_id=auth.uid()) and status='accepted' and ((requester_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid and recipient_id<>'366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) or app_private.yarnhub_is_platform_owner()));
