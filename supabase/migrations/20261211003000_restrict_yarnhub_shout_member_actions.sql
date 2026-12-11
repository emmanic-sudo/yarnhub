-- Supabase projects may have default per-role EXECUTE grants on newly created functions.
-- Explicitly remove anonymous access from member-only Shout endpoints.
revoke execute on function public.yarnhub_shout_status() from anon;
revoke execute on function public.yarnhub_shout_publish(text) from anon;
revoke execute on function public.yarnhub_shout_toggle_like(bigint) from anon;
revoke execute on function public.yarnhub_shout_add_comment(bigint,text,bigint) from anon;
revoke execute on function public.yarnhub_shout_toggle_repost(bigint) from anon;
revoke execute on function public.yarnhub_shout_notifications_list(integer) from anon;
revoke execute on function public.yarnhub_shout_notification_read(bigint) from anon;
