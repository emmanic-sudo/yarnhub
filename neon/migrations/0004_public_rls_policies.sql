-- Least-privilege API roles and compatibility for the one Supabase storage path helper.
DO $roles$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN
    CREATE ROLE anon NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN
    CREATE ROLE authenticated NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT;
  END IF;
END
$roles$;

CREATE SCHEMA IF NOT EXISTS storage;
CREATE OR REPLACE FUNCTION storage.foldername(p_name text)
RETURNS text[]
LANGUAGE sql IMMUTABLE
SET search_path TO ''
AS $function$
  SELECT CASE
    WHEN p_name IS NULL OR position('/' in p_name)=0 THEN ARRAY[]::text[]
    ELSE string_to_array(trim(both '/' from regexp_replace(p_name, '/[^/]*$', '')), '/')
  END;
$function$;

GRANT USAGE ON SCHEMA public, auth, app_private, storage TO anon, authenticated;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO authenticated;

-- Restore the existing owner's trusted role assignment; this was verified on the source.
INSERT INTO app_private.yarnhub_platform_roles(user_id,role)
VALUES ('42a12d78-6831-4ea2-bd45-f1ada94d75e5'::uuid,'owner')
ON CONFLICT (user_id) DO UPDATE SET role=EXCLUDED.role;

-- Ported from the read-only Supabase source: 156 policies across 86 public application tables.
-- Enable RLS first; policies preserve source expressions and roles.
ALTER TABLE public."conversations" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_bookmarks" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_categories" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_follows" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_notifications" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_replies" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_reply_likes" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_reports" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_topic_likes" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."forum_topics" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."friend_requests" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."game_room_messages" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."member_follows" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."member_profile_details" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."member_profile_effect_ownership" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."member_profile_frame_ownership" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."member_profile_privacy" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."member_profile_reports" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."member_profile_views" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."message_hidden" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."message_preferences" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."message_reports" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."messages" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_cosmetic_award_history" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_cosmetic_notifications" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_customization_assets" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_customization_designs" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_customization_recovery" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_customization_state" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_effect_catalog" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_effect_compatibility" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_frame_catalog" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_guestbook" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_guestbook_replies" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_likes" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_love_events" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_loves" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profile_reactions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."profiles" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."user_blocks" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_animal_catalog" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_animal_inventory" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_birthday_photo_requests" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_birthday_posts" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_celebration_events" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_celebration_wishes" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_announcements" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_member_removals" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_members" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_posts" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_topic_daily_awards" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_topic_likes" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_topics" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_club_weekly_awards" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_clubs" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_community_goals" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_confession_reactions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_confession_reports" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_confessions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_daily_answers" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_daily_questions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_animals" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_crop_catalog" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_news" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_plot_actions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_plots" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_system_notifications" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_telegram_candidates" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farm_telegrams" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_farms" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_goal_contributions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_member_activity" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_member_moments" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_member_rank_progress" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_moment_comments" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_moment_likes" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_moment_reports" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_rank_definitions" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_rank_history" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_special_status_awards" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_special_status_badge_assets" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_special_status_history" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_status_badge_assets" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_status_level_catalog" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_support_replies" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."yarnhub_support_tickets" ENABLE ROW LEVEL SECURITY;

CREATE POLICY "conversation members can update last activity" ON public.conversations AS PERMISSIVE FOR UPDATE TO authenticated USING ((((auth.uid() = user_one) OR (auth.uid() = user_two)) AND (((user_one <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) AND (user_two <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid)) OR app_private.yarnhub_is_platform_owner()))) WITH CHECK ((((auth.uid() = user_one) OR (auth.uid() = user_two)) AND (((user_one <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) AND (user_two <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid)) OR app_private.yarnhub_is_platform_owner())));

CREATE POLICY "conversation members can view" ON public.conversations AS PERMISSIVE FOR SELECT TO authenticated USING ((((auth.uid() = user_one) OR (auth.uid() = user_two)) AND (((user_one <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) AND (user_two <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid)) OR app_private.yarnhub_is_platform_owner())));

CREATE POLICY "members can start eligible conversations" ON public.conversations AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((created_by = ( SELECT auth.uid() AS uid)) AND (user_one = ( SELECT auth.uid() AS uid)) AND (user_two <> ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_can_message(( SELECT auth.uid() AS uid), user_two)));

CREATE POLICY forum_bookmarks_self ON public.forum_bookmarks AS PERMISSIVE FOR ALL TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY forum_categories_public_read ON public.forum_categories AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY forum_follows_self ON public.forum_follows AS PERMISSIVE FOR ALL TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY forum_notifications_self ON public.forum_notifications AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY forum_notifications_update_self ON public.forum_notifications AS PERMISSIVE FOR UPDATE TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY forum_replies_delete ON public.forum_replies AS PERMISSIVE FOR DELETE TO authenticated USING (((author_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM forum_topics t
  WHERE ((t.id = forum_replies.topic_id) AND app_private.is_forum_moderator(t.category_id))))));

CREATE POLICY forum_replies_insert ON public.forum_replies AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((author_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM forum_topics t
  WHERE ((t.id = forum_replies.topic_id) AND (NOT t.is_locked) AND ((t.visibility = 'public'::text) OR (t.author_id = auth.uid())))))));

CREATE POLICY forum_replies_read ON public.forum_replies AS PERMISSIVE FOR SELECT TO anon, authenticated USING (app_private.forum_can_read_topic(topic_id));

CREATE POLICY forum_reply_likes_delete ON public.forum_reply_likes AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY forum_reply_likes_insert ON public.forum_reply_likes AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM (forum_replies r
     JOIN forum_topics t ON ((t.id = r.topic_id)))
  WHERE ((r.id = forum_reply_likes.reply_id) AND (t.visibility = 'public'::text))))));

CREATE POLICY forum_reply_likes_read ON public.forum_reply_likes AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (forum_replies r
     JOIN forum_topics t ON ((t.id = r.topic_id)))
  WHERE ((r.id = forum_reply_likes.reply_id) AND (t.visibility = 'public'::text)))));

CREATE POLICY forum_reports_insert ON public.forum_reports AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((reporter_id = auth.uid()));

CREATE POLICY forum_reports_read_staff ON public.forum_reports AS PERMISSIVE FOR SELECT TO authenticated USING ((app_private.is_forum_admin() OR (EXISTS ( SELECT 1
   FROM forum_topics t
  WHERE ((t.id = forum_reports.topic_id) AND app_private.is_forum_moderator(t.category_id)))) OR (EXISTS ( SELECT 1
   FROM (forum_replies r
     JOIN forum_topics t ON ((t.id = r.topic_id)))
  WHERE ((r.id = forum_reports.reply_id) AND app_private.is_forum_moderator(t.category_id))))));

CREATE POLICY forum_reports_update_staff ON public.forum_reports AS PERMISSIVE FOR UPDATE TO authenticated USING ((app_private.is_forum_admin() OR (EXISTS ( SELECT 1
   FROM forum_topics t
  WHERE ((t.id = forum_reports.topic_id) AND app_private.is_forum_moderator(t.category_id)))) OR (EXISTS ( SELECT 1
   FROM (forum_replies r
     JOIN forum_topics t ON ((t.id = r.topic_id)))
  WHERE ((r.id = forum_reports.reply_id) AND app_private.is_forum_moderator(t.category_id)))))) WITH CHECK ((app_private.is_forum_admin() OR (EXISTS ( SELECT 1
   FROM forum_topics t
  WHERE ((t.id = forum_reports.topic_id) AND app_private.is_forum_moderator(t.category_id)))) OR (EXISTS ( SELECT 1
   FROM (forum_replies r
     JOIN forum_topics t ON ((t.id = r.topic_id)))
  WHERE ((r.id = forum_reports.reply_id) AND app_private.is_forum_moderator(t.category_id))))));

CREATE POLICY forum_topic_likes_delete ON public.forum_topic_likes AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = auth.uid()));

CREATE POLICY forum_topic_likes_insert ON public.forum_topic_likes AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM forum_topics t
  WHERE ((t.id = forum_topic_likes.topic_id) AND (t.visibility = 'public'::text))))));

CREATE POLICY forum_topic_likes_read ON public.forum_topic_likes AS PERMISSIVE FOR SELECT TO anon, authenticated USING ((EXISTS ( SELECT 1
   FROM forum_topics t
  WHERE ((t.id = forum_topic_likes.topic_id) AND (t.visibility = 'public'::text)))));

CREATE POLICY forum_topics_delete ON public.forum_topics AS PERMISSIVE FOR DELETE TO authenticated USING (((author_id = auth.uid()) OR app_private.is_forum_moderator(category_id)));

CREATE POLICY forum_topics_insert ON public.forum_topics AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((author_id = auth.uid()));

CREATE POLICY forum_topics_read ON public.forum_topics AS PERMISSIVE FOR SELECT TO anon, authenticated USING (((visibility = 'public'::text) OR (author_id = auth.uid()) OR app_private.is_forum_moderator(category_id)));

CREATE POLICY forum_topics_update ON public.forum_topics AS PERMISSIVE FOR UPDATE TO authenticated USING (((author_id = auth.uid()) OR app_private.is_forum_moderator(category_id))) WITH CHECK (((author_id = auth.uid()) OR app_private.is_forum_moderator(category_id)));

CREATE POLICY "Members can remove accepted friendships" ON public.friend_requests AS PERMISSIVE FOR DELETE TO authenticated USING ((((requester_id = auth.uid()) OR (recipient_id = auth.uid())) AND (status = 'accepted'::text) AND (((requester_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) AND (recipient_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid)) OR app_private.yarnhub_is_platform_owner())));

CREATE POLICY "Members can send friend requests" ON public.friend_requests AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((requester_id = auth.uid()) AND (requester_id <> recipient_id) AND (status = 'pending'::text) AND ((recipient_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) OR app_private.yarnhub_is_platform_owner()) AND ((requester_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) OR app_private.yarnhub_is_platform_owner())));

CREATE POLICY "Members can view their own friend requests" ON public.friend_requests AS PERMISSIVE FOR SELECT TO authenticated USING ((((requester_id = auth.uid()) OR (recipient_id = auth.uid())) AND (((requester_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) AND (recipient_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid)) OR app_private.yarnhub_is_platform_owner())));

CREATE POLICY "Participants can respond to friend requests" ON public.friend_requests AS PERMISSIVE FOR UPDATE TO authenticated USING ((((requester_id = auth.uid()) OR (recipient_id = auth.uid())) AND (((requester_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) AND (recipient_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid)) OR app_private.yarnhub_is_platform_owner()))) WITH CHECK ((((requester_id = auth.uid()) OR (recipient_id = auth.uid())) AND (status = ANY (ARRAY['accepted'::text, 'declined'::text, 'cancelled'::text])) AND (((requester_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) AND (recipient_id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid)) OR app_private.yarnhub_is_platform_owner())));

CREATE POLICY "game room members read fresh messages" ON public.game_room_messages AS PERMISSIVE FOR SELECT TO authenticated USING ((expires_at > now()));

CREATE POLICY "members send normal game room messages" ON public.game_room_messages AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (is_system = false) AND (system_kind IS NULL) AND (author_name IS NOT NULL) AND ((char_length(body) >= 1) AND (char_length(body) <= 500)) AND (expires_at <= ((created_at + '00:05:00'::interval) + '00:00:02'::interval))));

CREATE POLICY "Members can follow when neither side blocked" ON public.member_follows AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((follower_id = ( SELECT auth.uid() AS uid)) AND (NOT (EXISTS ( SELECT 1
   FROM user_blocks b
  WHERE (((b.blocker_id = member_follows.follower_id) AND (b.blocked_id = member_follows.followed_id)) OR ((b.blocker_id = member_follows.followed_id) AND (b.blocked_id = member_follows.follower_id))))))));

CREATE POLICY "Members can unfollow themselves" ON public.member_follows AS PERMISSIVE FOR DELETE TO authenticated USING ((follower_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members can view unblocked follow relationships" ON public.member_follows AS PERMISSIVE FOR SELECT TO authenticated USING ((NOT (EXISTS ( SELECT 1
   FROM user_blocks b
  WHERE (((b.blocker_id = member_follows.follower_id) AND (b.blocked_id = member_follows.followed_id)) OR ((b.blocker_id = member_follows.followed_id) AND (b.blocked_id = member_follows.follower_id)))))));

CREATE POLICY "Members create their own profile details" ON public.member_profile_details AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Members read their own profile details" ON public.member_profile_details AS PERMISSIVE FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Members update their own profile details" ON public.member_profile_details AS PERMISSIVE FOR UPDATE TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Members read their effect ownership" ON public.member_profile_effect_ownership AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Members read their frame ownership" ON public.member_profile_frame_ownership AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Admins review profile reports" ON public.member_profile_reports AS PERMISSIVE FOR UPDATE TO authenticated USING (app_private.yarnhub_is_profile_admin()) WITH CHECK (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read their own profile reports" ON public.member_profile_reports AS PERMISSIVE FOR SELECT TO authenticated USING (((reporter_id = ( SELECT auth.uid() AS uid)) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Members submit profile reports as themselves" ON public.member_profile_reports AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((reporter_id = ( SELECT auth.uid() AS uid)) AND (reported_user_id <> ( SELECT auth.uid() AS uid))));

CREATE POLICY "Members record their own profile visits" ON public.member_profile_views AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = viewer_id));

CREATE POLICY "Only profile owners can read their visitor records" ON public.member_profile_views AS PERMISSIVE FOR SELECT TO authenticated USING ((profile_user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "users can hide own messages" ON public.message_hidden AS PERMISSIVE FOR ALL TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY "users manage own message preferences" ON public.message_preferences AS PERMISSIVE FOR ALL TO authenticated USING ((user_id = auth.uid())) WITH CHECK ((user_id = auth.uid()));

CREATE POLICY "users report messages" ON public.message_reports AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((reporter_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM (messages m
     JOIN conversations c ON ((c.id = m.conversation_id)))
  WHERE ((m.id = message_reports.message_id) AND ((auth.uid() = c.user_one) OR (auth.uid() = c.user_two)))))));

CREATE POLICY "users view own reports" ON public.message_reports AS PERMISSIVE FOR SELECT TO authenticated USING ((reporter_id = auth.uid()));

CREATE POLICY "conversation members can view messages" ON public.messages AS PERMISSIVE FOR SELECT TO authenticated USING (((EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND ((auth.uid() = c.user_one) OR (auth.uid() = c.user_two))))) AND (NOT (EXISTS ( SELECT 1
   FROM message_hidden h
  WHERE ((h.message_id = messages.id) AND (h.user_id = auth.uid())))))));

CREATE POLICY "members can send eligible messages" ON public.messages AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((sender_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND (((c.user_one = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_can_message(( SELECT auth.uid() AS uid), c.user_two)) OR ((c.user_two = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_can_message(( SELECT auth.uid() AS uid), c.user_one))))))));

CREATE POLICY "participants can update message status or delete for all" ON public.messages AS PERMISSIVE FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND ((auth.uid() = c.user_one) OR (auth.uid() = c.user_two)))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND ((auth.uid() = c.user_one) OR (auth.uid() = c.user_two))))));

CREATE POLICY "Members read their cosmetic award history" ON public.profile_cosmetic_award_history AS PERMISSIVE FOR SELECT TO authenticated USING (((recipient_user_id = ( SELECT auth.uid() AS uid)) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Members mark their cosmetic notifications read" ON public.profile_cosmetic_notifications AS PERMISSIVE FOR UPDATE TO authenticated USING ((recipient_user_id = ( SELECT auth.uid() AS uid))) WITH CHECK ((recipient_user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members read their cosmetic notifications" ON public.profile_cosmetic_notifications AS PERMISSIVE FOR SELECT TO authenticated USING ((recipient_user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Owners can read their customisation assets" ON public.profile_customization_assets AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Premium members delete customisation assets" ON public.profile_customization_assets AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid))));

CREATE POLICY "Premium members update customisation assets" ON public.profile_customization_assets AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid)))) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid))));

CREATE POLICY "Premium members upload customisation assets" ON public.profile_customization_assets AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid))));

CREATE POLICY "Owners can read saved profile designs" ON public.profile_customization_designs AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Premium members delete saved profile designs" ON public.profile_customization_designs AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid))));

CREATE POLICY "Premium members manage saved profile designs" ON public.profile_customization_designs AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid))));

CREATE POLICY "Premium members update saved profile designs" ON public.profile_customization_designs AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid)))) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND app_private.yarnhub_has_active_profile_premium(( SELECT auth.uid() AS uid))));

CREATE POLICY "Owners can read recovery snapshots" ON public.profile_customization_recovery AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Owners can read active profile design state" ON public.profile_customization_state AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Admins manage effect catalogue" ON public.profile_effect_catalog AS PERMISSIVE FOR ALL TO authenticated USING (app_private.yarnhub_is_profile_admin()) WITH CHECK (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read published or owned effects" ON public.profile_effect_catalog AS PERMISSIVE FOR SELECT TO authenticated USING (((publication_status = 'published'::text) OR (EXISTS ( SELECT 1
   FROM member_profile_effect_ownership o
  WHERE ((o.effect_id = profile_effect_catalog.id) AND (o.user_id = ( SELECT auth.uid() AS uid))))) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Admins manage effect compatibility" ON public.profile_effect_compatibility AS PERMISSIVE FOR ALL TO authenticated USING (app_private.yarnhub_is_profile_admin()) WITH CHECK (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read effect compatibility" ON public.profile_effect_compatibility AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Admins manage frame catalogue" ON public.profile_frame_catalog AS PERMISSIVE FOR ALL TO authenticated USING (app_private.yarnhub_is_profile_admin()) WITH CHECK (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read published or owned frames" ON public.profile_frame_catalog AS PERMISSIVE FOR SELECT TO authenticated USING (((publication_status = 'published'::text) OR (EXISTS ( SELECT 1
   FROM member_profile_frame_ownership o
  WHERE ((o.frame_id = profile_frame_catalog.id) AND (o.user_id = ( SELECT auth.uid() AS uid))))) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Authors or profile owners can delete guestbook entries" ON public.profile_guestbook AS PERMISSIVE FOR DELETE TO authenticated USING (((( SELECT auth.uid() AS uid) = author_id) OR (( SELECT auth.uid() AS uid) = profile_user_id)));

CREATE POLICY "Members can read guestbooks when profile visibility allows" ON public.profile_guestbook AS PERMISSIVE FOR SELECT TO authenticated USING (app_private.yarnhub_can_read_profile_guestbook(profile_user_id));

CREATE POLICY "Members can read guestbook replies when profile visibility allo" ON public.profile_guestbook_replies AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM profile_guestbook e
  WHERE ((e.id = profile_guestbook_replies.guestbook_entry_id) AND app_private.yarnhub_can_read_profile_guestbook(e.profile_user_id)))));

CREATE POLICY "Profile owners can read their likes" ON public.profile_likes AS PERMISSIVE FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = profile_user_id));

CREATE POLICY "Profile owners can read their love events" ON public.profile_love_events AS PERMISSIVE FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = profile_user_id));

CREATE POLICY "Profile love counts are public" ON public.profile_loves AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "Members can remove their profile reactions" ON public.profile_reactions AS PERMISSIVE FOR DELETE TO authenticated USING ((( SELECT auth.uid() AS uid) = actor_id));

CREATE POLICY "Members can send profile reactions" ON public.profile_reactions AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((( SELECT auth.uid() AS uid) = actor_id) AND (profile_user_id <> actor_id)));

CREATE POLICY "Profile reactions are publicly readable" ON public.profile_reactions AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "Signed-in members can view profiles except private system accou" ON public.profiles AS PERMISSIVE FOR SELECT TO authenticated USING (((id <> '366e4f60-224e-4dcf-9ed7-1a81adaed0d7'::uuid) OR app_private.yarnhub_is_platform_owner()));

CREATE POLICY "Users can create their own profile" ON public.profiles AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = id));

CREATE POLICY "Users can update their own profile" ON public.profiles AS PERMISSIVE FOR UPDATE TO authenticated USING ((( SELECT auth.uid() AS uid) = id)) WITH CHECK ((( SELECT auth.uid() AS uid) = id));

CREATE POLICY "blocked members can detect a block" ON public.user_blocks AS PERMISSIVE FOR SELECT TO authenticated USING ((blocked_id = auth.uid()));

CREATE POLICY "users manage own blocks" ON public.user_blocks AS PERMISSIVE FOR ALL TO authenticated USING ((blocker_id = auth.uid())) WITH CHECK ((blocker_id = auth.uid()));

CREATE POLICY yarnhub_animal_catalog_read ON public.yarnhub_animal_catalog AS PERMISSIVE FOR SELECT TO authenticated USING (active);

CREATE POLICY yarnhub_my_animal_inventory_read ON public.yarnhub_animal_inventory AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members read own birthday photo request" ON public.yarnhub_birthday_photo_requests AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members upload own birthday photo choice" ON public.yarnhub_birthday_photo_requests AS PERMISSIVE FOR UPDATE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid))) WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Birthday posts are public" ON public.yarnhub_birthday_posts AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "Celebration events are public" ON public.yarnhub_celebration_events AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "Members create their own celebration" ON public.yarnhub_celebration_events AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Members update their own celebration" ON public.yarnhub_celebration_events AS PERMISSIVE FOR UPDATE TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Celebration wishes are public" ON public.yarnhub_celebration_wishes AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "Members can delete own celebration wishes" ON public.yarnhub_celebration_wishes AS PERMISSIVE FOR DELETE TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Members can post own celebration wishes" ON public.yarnhub_celebration_wishes AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Members can update own celebration wishes" ON public.yarnhub_celebration_wishes AS PERMISSIVE FOR UPDATE TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Club members can read announcements" ON public.yarnhub_club_announcements AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_club_members m
  WHERE ((m.club_id = yarnhub_club_announcements.club_id) AND (m.user_id = ( SELECT auth.uid() AS uid)) AND (m.status = 'active'::text)))));

CREATE POLICY "Club owners can read removal log" ON public.yarnhub_club_member_removals AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_clubs c
  WHERE ((c.id = yarnhub_club_member_removals.club_id) AND (c.owner_id = ( SELECT auth.uid() AS uid))))));

CREATE POLICY "Members can read active club memberships and own history" ON public.yarnhub_club_members AS PERMISSIVE FOR SELECT TO authenticated USING (((status = 'active'::text) OR (user_id = ( SELECT auth.uid() AS uid))));

CREATE POLICY "Signed-in members can read club posts" ON public.yarnhub_club_posts AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_club_members m
  WHERE ((m.club_id = yarnhub_club_posts.club_id) AND (m.user_id = ( SELECT auth.uid() AS uid)) AND (m.status = 'active'::text)))));

CREATE POLICY "Members can read daily topic awards" ON public.yarnhub_club_topic_daily_awards AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Members can read active topic likes" ON public.yarnhub_club_topic_likes AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (yarnhub_club_topics t
     JOIN yarnhub_club_members m ON ((m.club_id = t.club_id)))
  WHERE ((t.id = yarnhub_club_topic_likes.topic_id) AND (m.user_id = ( SELECT auth.uid() AS uid)) AND (m.status = 'active'::text)))));

CREATE POLICY "Signed-in members can read club topics" ON public.yarnhub_club_topics AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_club_members m
  WHERE ((m.club_id = yarnhub_club_topics.club_id) AND (m.user_id = ( SELECT auth.uid() AS uid)) AND (m.status = 'active'::text)))));

CREATE POLICY "Members can read weekly club awards" ON public.yarnhub_club_weekly_awards AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Signed-in members can discover active clubs" ON public.yarnhub_clubs AS PERMISSIVE FOR SELECT TO authenticated USING ((status = 'active'::text));

CREATE POLICY "Community goals visible to members" ON public.yarnhub_community_goals AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Members can change their own reaction" ON public.yarnhub_confession_reactions AS PERMISSIVE FOR UPDATE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid))) WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members can react to approved confessions" ON public.yarnhub_confession_reactions AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_confessions c
  WHERE ((c.id = yarnhub_confession_reactions.confession_id) AND (c.status = 'approved'::text) AND (c.expires_at > now()))))));

CREATE POLICY "Members can remove their own reaction" ON public.yarnhub_confession_reactions AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Staff can inspect reactions" ON public.yarnhub_confession_reactions AS PERMISSIVE FOR SELECT TO authenticated USING (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff));

CREATE POLICY "Members report approved confessions" ON public.yarnhub_confession_reports AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((reporter_user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_confessions c
  WHERE ((c.id = yarnhub_confession_reports.confession_id) AND (c.status = 'approved'::text))))));

CREATE POLICY "Staff inspect confession reports" ON public.yarnhub_confession_reports AS PERMISSIVE FOR SELECT TO authenticated USING (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff));

CREATE POLICY "Staff remove confession reports" ON public.yarnhub_confession_reports AS PERMISSIVE FOR DELETE TO authenticated USING (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff));

CREATE POLICY "Approved confessions and staff access" ON public.yarnhub_confessions AS PERMISSIVE FOR SELECT TO authenticated USING ((((status = 'approved'::text) AND (expires_at > now())) OR ( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)));

CREATE POLICY "Staff moderate confessions" ON public.yarnhub_confessions AS PERMISSIVE FOR UPDATE TO authenticated USING (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)) WITH CHECK (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff));

CREATE POLICY "Members answer active daily question" ON public.yarnhub_daily_answers AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_daily_questions q
  WHERE ((q.id = yarnhub_daily_answers.question_id) AND (q.status = 'active'::text) AND (q.expires_at > now()))))));

CREATE POLICY "Members edit own answer while active" ON public.yarnhub_daily_answers AS PERMISSIVE FOR UPDATE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_daily_questions q
  WHERE ((q.id = yarnhub_daily_answers.question_id) AND (q.status = 'active'::text) AND (q.expires_at > now())))))) WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_daily_questions q
  WHERE ((q.id = yarnhub_daily_answers.question_id) AND (q.status = 'active'::text) AND (q.expires_at > now()))))));

CREATE POLICY "Members read daily answers" ON public.yarnhub_daily_answers AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_daily_questions q
  WHERE ((q.id = yarnhub_daily_answers.question_id) AND (q.status = ANY (ARRAY['active'::text, 'expired'::text]))))));

CREATE POLICY "Members read daily questions" ON public.yarnhub_daily_questions AS PERMISSIVE FOR SELECT TO authenticated USING (((status = ANY (ARRAY['active'::text, 'expired'::text])) OR ( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)));

CREATE POLICY yarnhub_my_animal_read ON public.yarnhub_farm_animals AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Authenticated members can read active farm crops" ON public.yarnhub_farm_crop_catalog AS PERMISSIVE FOR SELECT TO authenticated USING ((active = true));

CREATE POLICY yarnhub_farm_news_read_active ON public.yarnhub_farm_news AS PERMISSIVE FOR SELECT TO authenticated USING ((expires_at > now()));

CREATE POLICY "Members can view actions on their own farm plots" ON public.yarnhub_farm_plot_actions AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM (yarnhub_farm_plots p
     JOIN yarnhub_farms f ON ((f.id = p.farm_id)))
  WHERE ((p.id = yarnhub_farm_plot_actions.plot_id) AND (f.user_id = ( SELECT auth.uid() AS uid))))));

CREATE POLICY "Members can plant their own farm plots" ON public.yarnhub_farm_plots AS PERMISSIVE FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_farms f
  WHERE ((f.id = yarnhub_farm_plots.farm_id) AND (f.user_id = ( SELECT auth.uid() AS uid)))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM yarnhub_farms f
  WHERE ((f.id = yarnhub_farm_plots.farm_id) AND (f.user_id = ( SELECT auth.uid() AS uid))))));

CREATE POLICY "Members can view their own farm plots" ON public.yarnhub_farm_plots AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_farms f
  WHERE ((f.id = yarnhub_farm_plots.farm_id) AND (f.user_id = ( SELECT auth.uid() AS uid))))));

CREATE POLICY "Members can mark their own farm system notifications read" ON public.yarnhub_farm_system_notifications AS PERMISSIVE FOR UPDATE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid))) WITH CHECK ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members can view their own farm system notifications" ON public.yarnhub_farm_system_notifications AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members can view their own farm telegrams" ON public.yarnhub_farm_telegrams AS PERMISSIVE FOR SELECT TO authenticated USING (((sender_user_id = ( SELECT auth.uid() AS uid)) OR (recipient_user_id = ( SELECT auth.uid() AS uid))));

CREATE POLICY "Members can create their own farm" ON public.yarnhub_farms AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Members can view their own farm" ON public.yarnhub_farms AS PERMISSIVE FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Goal contributions visible to members" ON public.yarnhub_goal_contributions AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Members create own moments" ON public.yarnhub_member_moments AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (status = 'active'::text) AND (expires_at > now()) AND (expires_at <= (created_at + '7 days 00:01:00'::interval)) AND ((storage.foldername(image_path))[1] = (( SELECT auth.uid() AS uid))::text)));

CREATE POLICY "Members read visible moments and expired cleanup paths" ON public.yarnhub_member_moments AS PERMISSIVE FOR SELECT TO authenticated USING ((((status = 'active'::text) AND (expires_at > now())) OR (user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)));

CREATE POLICY "Owners delete own moments and staff moderate" ON public.yarnhub_member_moments AS PERMISSIVE FOR DELETE TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)));

CREATE POLICY "Staff hide moments" ON public.yarnhub_member_moments AS PERMISSIVE FOR UPDATE TO authenticated USING (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)) WITH CHECK (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff));

CREATE POLICY "Members can read their own rank progress" ON public.yarnhub_member_rank_progress AS PERMISSIVE FOR SELECT TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members comment on active moments" ON public.yarnhub_moment_comments AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_member_moments m
  WHERE ((m.id = yarnhub_moment_comments.moment_id) AND (m.status = 'active'::text) AND (m.expires_at > now()))))));

CREATE POLICY "Members delete own comments" ON public.yarnhub_moment_comments AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members read comments on active moments" ON public.yarnhub_moment_comments AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_member_moments m
  WHERE ((m.id = yarnhub_moment_comments.moment_id) AND (m.status = 'active'::text) AND (m.expires_at > now())))));

CREATE POLICY "Members like active moments" ON public.yarnhub_moment_likes AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_member_moments m
  WHERE ((m.id = yarnhub_moment_likes.moment_id) AND (m.status = 'active'::text) AND (m.expires_at > now()))))));

CREATE POLICY "Members read moment likes" ON public.yarnhub_moment_likes AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM yarnhub_member_moments m
  WHERE ((m.id = yarnhub_moment_likes.moment_id) AND (m.status = 'active'::text) AND (m.expires_at > now())))));

CREATE POLICY "Members remove own likes" ON public.yarnhub_moment_likes AS PERMISSIVE FOR DELETE TO authenticated USING ((user_id = ( SELECT auth.uid() AS uid)));

CREATE POLICY "Members report active moments" ON public.yarnhub_moment_reports AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((reporter_user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM yarnhub_member_moments m
  WHERE ((m.id = yarnhub_moment_reports.moment_id) AND (m.status = 'active'::text) AND (m.expires_at > now()))))));

CREATE POLICY "Staff read moment reports" ON public.yarnhub_moment_reports AS PERMISSIVE FOR SELECT TO authenticated USING (( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff));

CREATE POLICY "Rank definitions are public" ON public.yarnhub_rank_definitions AS PERMISSIVE FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "Members can read own rank history" ON public.yarnhub_rank_history AS PERMISSIVE FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id));

CREATE POLICY "Admins can read all special status awards" ON public.yarnhub_special_status_awards AS PERMISSIVE FOR SELECT TO authenticated USING (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read their special status" ON public.yarnhub_special_status_awards AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Admins manage official special status badge assets" ON public.yarnhub_special_status_badge_assets AS PERMISSIVE FOR ALL TO authenticated USING (app_private.yarnhub_is_profile_admin()) WITH CHECK (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read official special status badge assets" ON public.yarnhub_special_status_badge_assets AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Members read their special status history" ON public.yarnhub_special_status_history AS PERMISSIVE FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) OR app_private.yarnhub_is_profile_admin()));

CREATE POLICY "Admins manage official status badge assets" ON public.yarnhub_status_badge_assets AS PERMISSIVE FOR ALL TO authenticated USING (app_private.yarnhub_is_profile_admin()) WITH CHECK (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read official status badge assets" ON public.yarnhub_status_badge_assets AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Admins manage status levels" ON public.yarnhub_status_level_catalog AS PERMISSIVE FOR ALL TO authenticated USING (app_private.yarnhub_is_profile_admin()) WITH CHECK (app_private.yarnhub_is_profile_admin());

CREATE POLICY "Members read status levels" ON public.yarnhub_status_level_catalog AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE POLICY "Ticket owner or support staff can view replies" ON public.yarnhub_support_replies AS PERMISSIVE FOR SELECT TO authenticated USING (((EXISTS ( SELECT 1
   FROM yarnhub_support_tickets t
  WHERE ((t.id = yarnhub_support_replies.ticket_id) AND (t.user_id = ( SELECT auth.uid() AS uid))))) OR ( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)));

CREATE POLICY "Ticket owner or support staff can view tickets" ON public.yarnhub_support_tickets AS PERMISSIVE FOR SELECT TO authenticated USING (((( SELECT auth.uid() AS uid) = user_id) OR ( SELECT yarnhub_is_support_staff() AS yarnhub_is_support_staff)));
