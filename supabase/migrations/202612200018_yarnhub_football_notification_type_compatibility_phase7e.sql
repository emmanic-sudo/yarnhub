alter table app_private.yarnhub_shout_notifications drop constraint if exists yarnhub_shout_notifications_notification_type_check;
alter table app_private.yarnhub_shout_notifications add constraint yarnhub_shout_notifications_notification_type_check
check (notification_type = any(array['like','comment','reply','tag','repost','achievement']) or notification_type like 'football_%');
