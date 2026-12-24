-- Supabase-compatible JWT claim helpers for YarnHub's Neon Data API.
-- Data API provisioning must use skip_auth_schema=true because this schema is maintained here.
CREATE SCHEMA IF NOT EXISTS auth;

CREATE OR REPLACE FUNCTION auth.uid()
RETURNS uuid
LANGUAGE sql STABLE
AS $$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claim.sub', true), ''),
    NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'
  )::uuid;
$$;

CREATE OR REPLACE FUNCTION auth.role()
RETURNS text
LANGUAGE sql STABLE
AS $$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claim.role', true), ''),
    NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'
  );
$$;

CREATE OR REPLACE FUNCTION auth.jwt()
RETURNS jsonb
LANGUAGE sql STABLE
AS $$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claims', true), '')::jsonb,
    '{}'::jsonb
  );
$$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_is_platform_owner()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM app_private.yarnhub_platform_roles r
    WHERE r.user_id = auth.uid() AND r.role = 'owner'
  );
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_is_platform_owner()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT app_private.yarnhub_is_platform_owner();
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_is_profile_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM app_private.yarnhub_platform_roles r
    WHERE r.user_id = auth.uid() AND r.role IN ('owner','admin')
  );
$function$;

CREATE OR REPLACE FUNCTION public.yarnhub_is_support_staff()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1 FROM app_private.yarnhub_platform_roles r
    WHERE r.user_id = auth.uid() AND r.role IN ('owner','admin','moderator')
  );
$function$;

CREATE OR REPLACE FUNCTION app_private.is_forum_admin()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app_private.forum_staff_roles s
    WHERE s.user_id = auth.uid() AND s.role = 'admin'
  );
$function$;

CREATE OR REPLACE FUNCTION app_private.is_forum_moderator(p_category_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT
    EXISTS (
      SELECT 1 FROM app_private.forum_staff_roles s
      WHERE s.user_id = auth.uid()
        AND (s.role = 'admin' OR (s.role = 'moderator' AND s.category_id = p_category_id))
    )
    OR EXISTS (
      SELECT 1 FROM app_private.yarnhub_platform_roles r
      WHERE r.user_id = auth.uid() AND r.role IN ('owner','admin','moderator')
    );
$function$;

CREATE OR REPLACE FUNCTION app_private.forum_can_read_topic(p_topic_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.forum_topics t
    WHERE t.id = p_topic_id
      AND (t.visibility = 'public' OR t.author_id = auth.uid()
           OR app_private.is_forum_moderator(t.category_id))
  );
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_are_friends(p_user_one uuid, p_user_two uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT p_user_one IS NOT NULL AND p_user_two IS NOT NULL AND p_user_one <> p_user_two
    AND EXISTS (
      SELECT 1 FROM public.friend_requests fr
      WHERE fr.status='accepted'
        AND ((fr.requester_id=p_user_one AND fr.recipient_id=p_user_two)
          OR (fr.requester_id=p_user_two AND fr.recipient_id=p_user_one))
    )
    AND NOT EXISTS (
      SELECT 1 FROM public.user_blocks b
      WHERE (b.blocker_id=p_user_one AND b.blocked_id=p_user_two)
         OR (b.blocker_id=p_user_two AND b.blocked_id=p_user_one)
    );
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_can_message(p_sender uuid, p_recipient uuid)
RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_is_friend boolean := false;
  v_is_following boolean := false;
  v_allow_from text := 'everyone';
BEGIN
  IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM p_sender
     OR p_sender IS NULL OR p_recipient IS NULL OR p_sender = p_recipient THEN
    RETURN false;
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.user_blocks b
    WHERE (b.blocker_id=p_sender AND b.blocked_id=p_recipient)
       OR (b.blocker_id=p_recipient AND b.blocked_id=p_sender)
  ) THEN RETURN false; END IF;
  SELECT EXISTS (
    SELECT 1 FROM public.friend_requests fr
    WHERE fr.status='accepted'
      AND ((fr.requester_id=p_sender AND fr.recipient_id=p_recipient)
        OR (fr.requester_id=p_recipient AND fr.recipient_id=p_sender))
  ) INTO v_is_friend;
  SELECT EXISTS (
    SELECT 1 FROM public.member_follows f
    WHERE f.follower_id=p_sender AND f.followed_id=p_recipient
  ) INTO v_is_following;
  SELECT mp.allow_from INTO v_allow_from
  FROM public.message_preferences mp WHERE mp.user_id=p_recipient;
  IF COALESCE(v_allow_from,'everyone')='friends' THEN RETURN v_is_friend; END IF;
  RETURN v_is_friend OR v_is_following;
END;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_can_read_profile_guestbook(p_profile_user_id uuid)
RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_locked boolean := false;
BEGIN
  IF v_uid IS NULL OR p_profile_user_id IS NULL THEN RETURN false; END IF;
  IF v_uid = p_profile_user_id THEN RETURN true; END IF;
  IF EXISTS (
    SELECT 1 FROM public.user_blocks b
    WHERE (b.blocker_id=v_uid AND b.blocked_id=p_profile_user_id)
       OR (b.blocker_id=p_profile_user_id AND b.blocked_id=v_uid)
  ) THEN RETURN false; END IF;
  SELECT COALESCE(p.premium_lock_guestbook,false) AND EXISTS (
    SELECT 1 FROM app_private.yarnhub_vip_memberships vm
    WHERE vm.user_id=p.id AND (vm.expires_at IS NULL OR vm.expires_at > now())
  ) INTO v_locked
  FROM public.profiles p WHERE p.id=p_profile_user_id;
  RETURN NOT COALESCE(v_locked,false);
END;
$function$;

CREATE OR REPLACE FUNCTION app_private.yarnhub_has_active_profile_premium(p_user_id uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT p_user_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM app_private.yarnhub_vip_memberships vm
    WHERE vm.user_id=p_user_id AND (vm.expires_at IS NULL OR vm.expires_at > now())
  );
$function$;
