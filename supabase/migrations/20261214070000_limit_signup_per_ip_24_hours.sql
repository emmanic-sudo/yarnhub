-- Restrict YarnHub account creation to one signup per public IP every 24 hours.
-- The Auth Before User Created hook supplies metadata.ip_address.
-- Only a SHA-256 digest is stored; raw IP addresses are never persisted.

create extension if not exists pgcrypto with schema extensions;

create table if not exists private.yarnhub_signup_ip_limits (
  ip_hash text primary key,
  last_signup_attempt_at timestamptz not null default now()
);

revoke all on table private.yarnhub_signup_ip_limits from public, anon, authenticated, service_role;
grant usage on schema private to supabase_auth_admin;
grant select, insert, update on table private.yarnhub_signup_ip_limits to supabase_auth_admin;

create or replace function public.yarnhub_before_user_created_ip_limit(event jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  raw_ip text;
  normalized_ip text;
  ip_digest text;
  allowed boolean := false;
begin
  raw_ip := event->'metadata'->>'ip_address';

  if raw_ip is null or btrim(raw_ip) = '' then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'http_code', 403,
        'message', 'We could not verify your network. Please try again later.'
      )
    );
  end if;

  begin
    normalized_ip := host(raw_ip::inet);
  exception when others then
    return jsonb_build_object(
      'error', jsonb_build_object(
        'http_code', 403,
        'message', 'We could not verify your network. Please try again later.'
      )
    );
  end;

  ip_digest := encode(extensions.digest(convert_to(normalized_ip, 'UTF8'), 'sha256'), 'hex');

  insert into private.yarnhub_signup_ip_limits as limits (ip_hash, last_signup_attempt_at)
  values (ip_digest, now())
  on conflict (ip_hash) do update
    set last_signup_attempt_at = excluded.last_signup_attempt_at
    where limits.last_signup_attempt_at <= now() - interval '24 hours'
  returning true into allowed;

  if coalesce(allowed, false) then
    return '{}'::jsonb;
  end if;

  return jsonb_build_object(
    'error', jsonb_build_object(
      'http_code', 429,
      'message', 'An account has already been registered from this network recently. Please wait 24 hours before creating another YarnHub account.'
    )
  );
end;
$function$;

revoke all on function public.yarnhub_before_user_created_ip_limit(jsonb) from public, anon, authenticated;
grant execute on function public.yarnhub_before_user_created_ip_limit(jsonb) to supabase_auth_admin;
