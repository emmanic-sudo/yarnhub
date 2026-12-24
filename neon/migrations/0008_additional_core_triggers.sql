-- Additional non-football triggers whose source routines and target tables are present.
CREATE TRIGGER yarnhub_economy_admin_audit_immutable BEFORE DELETE OR UPDATE ON app_private.yarnhub_economy_admin_audit FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_prevent_economy_audit_mutation();

CREATE TRIGGER yarnhub_shout_member_day_winner AFTER INSERT ON app_private.yarnhub_member_day_awards FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_shout_member_day_announcement();

CREATE TRIGGER yarnhub_platform_owner_guard BEFORE INSERT OR DELETE OR UPDATE ON app_private.yarnhub_platform_roles FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_protect_platform_owner();

CREATE TRIGGER yarnhub_shout_comment_notifications AFTER INSERT ON app_private.yarnhub_shout_comments FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_shout_comment_tag_notifications();

CREATE TRIGGER yarnhub_shout_comment_vip_tag_gate BEFORE INSERT OR UPDATE OF content ON app_private.yarnhub_shout_comments FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_shout_handle_tags();

CREATE TRIGGER yarnhub_shout_tag_notifications AFTER INSERT ON app_private.yarnhub_shouts FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_shout_notify_tags();

CREATE TRIGGER yarnhub_shout_vip_tag_gate BEFORE INSERT OR UPDATE OF content ON app_private.yarnhub_shouts FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_shout_handle_tags();

CREATE TRIGGER yarnhub_goal_forum_reply AFTER INSERT ON public.forum_replies FOR EACH ROW EXECUTE FUNCTION public.yarnhub_record_goal_activity();

CREATE TRIGGER yarnhub_goal_forum_topic AFTER INSERT ON public.forum_topics FOR EACH ROW EXECUTE FUNCTION public.yarnhub_record_goal_activity();

CREATE TRIGGER yarnhub_guard_friend_request BEFORE INSERT OR UPDATE ON public.friend_requests FOR EACH ROW EXECUTE FUNCTION public.yarnhub_guard_friend_request();

CREATE TRIGGER yarnhub_guard_game_room_message BEFORE INSERT ON public.game_room_messages FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_guard_game_room_message();

CREATE TRIGGER yarnhub_guard_message_update_trigger BEFORE UPDATE ON public.messages FOR EACH ROW EXECUTE FUNCTION public.yarnhub_guard_message_update();

CREATE TRIGGER profile_cosmetic_award_history_immutable BEFORE DELETE OR UPDATE ON public.profile_cosmetic_award_history FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_prevent_cosmetic_history_mutation();

CREATE TRIGGER yarnhub_preserve_starter_effects_on_archive AFTER UPDATE OF publication_status ON public.profile_effect_catalog FOR EACH ROW WHEN (((old.publication_status = 'published'::text) AND (new.publication_status = 'archived'::text) AND (old.award_class = 'starter'::text))) EXECUTE FUNCTION app_private.yarnhub_preserve_starter_cosmetic_owners();

CREATE TRIGGER yarnhub_preserve_starter_frames_on_archive AFTER UPDATE OF publication_status ON public.profile_frame_catalog FOR EACH ROW WHEN (((old.publication_status = 'published'::text) AND (new.publication_status = 'archived'::text) AND (old.category = 'starter'::text))) EXECUTE FUNCTION app_private.yarnhub_preserve_starter_cosmetic_owners();

CREATE TRIGGER yarnhub_sync_public_nickname BEFORE INSERT OR UPDATE OF username, display_name ON public.profiles FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_sync_public_nickname();
