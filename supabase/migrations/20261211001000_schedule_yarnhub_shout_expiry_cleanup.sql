-- Ensure seven-day Shout expiry is physically cleaned up every day at midnight Nigeria time.
create or replace function app_private.yarnhub_cleanup_shouts()
returns void language plpgsql security definer set search_path = ''
as $function$
begin
  delete from app_private.yarnhub_shouts where expires_at <= now();
  delete from app_private.yarnhub_shout_daily_usage
  where local_date < (now() at time zone 'Africa/Lagos')::date - 35;
end;
$function$;
revoke all on function app_private.yarnhub_cleanup_shouts() from public,anon,authenticated;
do $$
declare v_job_id bigint;
begin
  select jobid into v_job_id from cron.job where jobname='yarnhub-shout-expiry';
  if v_job_id is not null then perform cron.unschedule(v_job_id); end if;
  perform cron.schedule('yarnhub-shout-expiry','0 23 * * *','select app_private.yarnhub_cleanup_shouts();');
end;
$$;
