-- Phase 18B: scheduled provider jobs are server-to-server only.
-- The Edge Function uses the service_role credential; no browser role needs these RPCs.
revoke all on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) from public,anon,authenticated;
revoke all on function public.yarnhub_provider_cron_settle(text) from public,anon,authenticated;
grant execute on function public.yarnhub_provider_cron_dispatch(text,text,jsonb) to service_role;
grant execute on function public.yarnhub_provider_cron_settle(text) to service_role;
