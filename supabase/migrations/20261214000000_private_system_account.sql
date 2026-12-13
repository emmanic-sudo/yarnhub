-- Keep the YarnHub System profile private to the permanent Owner.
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


grant usage on schema app_private to anon,authenticated;
revoke all on function app_private.yarnhub_is_platform_owner() from public;
grant execute on function app_private.yarnhub_is_platform_owner() to anon,authenticated;

drop policy if exists "Public profiles are viewable by everyone" on public.profiles;
drop policy if exists "Public profiles are viewable except private system account" on public.profiles;
create policy "Public profiles are viewable except private system account"
on public.profiles for select to anon,authenticated
using (
 id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid
 or (select app_private.yarnhub_is_platform_owner())
);
