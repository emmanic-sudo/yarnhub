create or replace function public.yarnhub_expire_farm_telegrams()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_t record;
  v_count integer := 0;
begin
  for v_t in
    select t.id,t.sender_farm_id,t.fp_amount
    from public.yarnhub_farm_telegrams t
    where t.status='pending' and t.expires_at<=pg_catalog.clock_timestamp()
    for update skip locked
  loop
    update public.yarnhub_farm_telegrams
    set status='expired',responded_at=pg_catalog.clock_timestamp()
    where id=v_t.id and status='pending';
    if found then
      update public.yarnhub_farms
      set available_fp=available_fp+v_t.fp_amount,updated_at=pg_catalog.clock_timestamp()
      where id=v_t.sender_farm_id;
      v_count:=v_count+1;
    end if;
  end loop;
  return v_count;
end;
$function$;
revoke all on function public.yarnhub_expire_farm_telegrams() from public, anon;
grant execute on function public.yarnhub_expire_farm_telegrams() to authenticated;

do $$
declare
  v_job_id bigint;
begin
  select jobid into v_job_id from cron.job where jobname='yarnhub-farm-telegram-expiry';
  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;
  perform cron.schedule('yarnhub-farm-telegram-expiry','* * * * *','select public.yarnhub_expire_farm_telegrams();');
end;
$$;
