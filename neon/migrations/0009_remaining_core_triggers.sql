-- Additional non-football triggers installed after routine/table dependency checks.
CREATE TRIGGER yarnhub_remove_follows_after_block AFTER INSERT ON public.user_blocks FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_remove_follows_on_block();

CREATE TRIGGER yarnhub_confession_expiry_trigger BEFORE INSERT OR UPDATE OF status ON public.yarnhub_confessions FOR EACH ROW EXECUTE FUNCTION public.yarnhub_set_confession_expiry();

CREATE TRIGGER yarnhub_farm_telegram_accepted_notification AFTER UPDATE OF status ON public.yarnhub_farm_telegrams FOR EACH ROW EXECUTE FUNCTION public.yarnhub_notify_sender_telegram_accepted();

CREATE TRIGGER yarnhub_sync_permanent_crop_unlocks AFTER INSERT OR UPDATE OF level ON public.yarnhub_farms FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_sync_permanent_crop_unlocks();

CREATE TRIGGER yarnhub_moment_daily_limit_trigger BEFORE INSERT ON public.yarnhub_member_moments FOR EACH ROW WHEN ((new.status = 'active'::text)) EXECUTE FUNCTION public.yarnhub_enforce_moment_daily_limit();

CREATE TRIGGER yarnhub_special_status_history_immutable BEFORE DELETE OR UPDATE ON public.yarnhub_special_status_history FOR EACH ROW EXECUTE FUNCTION app_private.yarnhub_prevent_cosmetic_history_mutation();
