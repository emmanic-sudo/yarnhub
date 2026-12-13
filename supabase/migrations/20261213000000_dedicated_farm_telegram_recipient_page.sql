-- Dedicated Farm Telegram recipient preview and recipient-bound sending.
create or replace function public.yarnhub_get_farm_telegram_target(p_exclude_user_id uuid default null)
returns table(id uuid, username text, display_name text, avatar_url text, member_number bigint)
language plpgsql
security definer
set search_path = ''
as $function$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Please sign in to view a Telegram recipient.'; end if;
  return query
  select p.id, p.username, p.display_name, p.avatar_url, p.member_number
  from public.profiles p
  where p.id <> v_user
    and (p_exclude_user_id is null or p.id <> p_exclude_user_id)
  order by pg_catalog.random()
  limit 1;
end;
$function$;

create or replace function public.yarnhub_send_farm_telegram_to(p_plot_id uuid, p_recipient_id uuid)
returns table(telegram_id uuid, recipient_display_name text, crop text, fp_cost bigint, expires_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user uuid := auth.uid();
  v_farm public.yarnhub_farms%rowtype;
  v_plot public.yarnhub_farm_plots%rowtype;
  v_recipient_name text;
  v_cost bigint;
  v_id uuid;
  v_expiry timestamptz;
begin
  if v_user is null then raise exception 'Please sign in to send a Telegram.'; end if;
  if p_recipient_id is null or p_recipient_id = v_user then raise exception 'Choose a valid Telegram recipient.'; end if;

  select p.* into v_plot
  from public.yarnhub_farm_plots p
  join public.yarnhub_farms f on f.id = p.farm_id
  where p.id = p_plot_id and f.user_id = v_user
  for update of p;
  if not found then raise exception 'Crop plot not found.'; end if;
  if v_plot.crop_key is null or v_plot.planted_at is null then raise exception 'This plot has no active crop.'; end if;
  if v_plot.plot_status not in ('planted','growing','mature') then raise exception 'This crop cannot receive a Telegram.'; end if;
  if v_plot.ready_at > pg_catalog.clock_timestamp() then raise exception 'Your crop must finish growing before you can send a Telegram.'; end if;
  if exists (select 1 from public.yarnhub_farm_telegrams t where t.plot_id = v_plot.id and t.crop_planted_at = v_plot.planted_at) then
    raise exception 'A Telegram has already been sent for this crop. You cannot send another one.';
  end if;

  v_cost := case v_plot.crop_key
    when 'chili' then 100 when 'beet' then 250 when 'pumpkin' then 400
    when 'pineapple' then 600 when 'apple' then 900 when 'orange' then 1300
    when 'grapes' then 1800 when 'strawberry' then 2400 when 'watermelon' then 3000
  end;
  if v_cost is null then raise exception 'Telegram is unavailable for this crop.'; end if;

  select * into v_farm from public.yarnhub_farms f where f.user_id = v_user for update;
  if not found then raise exception 'Your farm could not be found.'; end if;
  if v_farm.available_fp < v_cost then raise exception 'You need % FP to send this Telegram.', v_cost; end if;

  select coalesce(nullif(p.display_name,''), p.username) into v_recipient_name
  from public.profiles p where p.id = p_recipient_id;
  if not found then raise exception 'The selected member is no longer available. Reload to choose another member.'; end if;

  update public.yarnhub_farms set available_fp = available_fp - v_cost, updated_at = pg_catalog.clock_timestamp() where id = v_farm.id;
  update public.yarnhub_farm_plots set plot_status = 'mature' where id = v_plot.id and plot_status <> 'mature';

  v_expiry := pg_catalog.clock_timestamp() + interval '24 hours';
  insert into public.yarnhub_farm_telegrams(sender_user_id, recipient_user_id, sender_farm_id, plot_id, crop_key, crop_planted_at, fp_amount, expires_at)
  values (v_user, p_recipient_id, v_farm.id, v_plot.id, v_plot.crop_key, v_plot.planted_at, v_cost, v_expiry)
  returning id into v_id;

  return query select v_id, v_recipient_name, v_plot.crop_key, v_cost, v_expiry;
end;
$function$;

revoke all on function public.yarnhub_get_farm_telegram_target(uuid) from public, anon;
grant execute on function public.yarnhub_get_farm_telegram_target(uuid) to authenticated;
revoke all on function public.yarnhub_send_farm_telegram_to(uuid,uuid) from public, anon;
grant execute on function public.yarnhub_send_farm_telegram_to(uuid,uuid) to authenticated;
