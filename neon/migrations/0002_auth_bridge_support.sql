-- 0002: private custom-auth refresh-token and login-throttle storage.
-- No source credentials are imported by this migration.
create table if not exists app_private.yarnhub_auth_refresh_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  token_hash text not null unique,
  family_id uuid not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at timestamptz,
  revoked_at timestamptz,
  replaced_by uuid references app_private.yarnhub_auth_refresh_tokens(id),
  user_agent_hash text,
  ip_hash text,
  constraint yarnhub_auth_refresh_token_hash_nonempty check (length(token_hash) >= 40),
  constraint yarnhub_auth_refresh_expiry_after_creation check (expires_at > created_at)
);

create index if not exists yarnhub_auth_refresh_user_active_idx
  on app_private.yarnhub_auth_refresh_tokens(user_id, expires_at)
  where revoked_at is null;

create index if not exists yarnhub_auth_refresh_family_idx
  on app_private.yarnhub_auth_refresh_tokens(family_id);

create table if not exists app_private.yarnhub_auth_rate_limits (
  subject_hash text not null,
  ip_hash text not null,
  window_started_at timestamptz not null,
  failure_count integer not null default 0,
  blocked_until timestamptz,
  updated_at timestamptz not null default now(),
  primary key (subject_hash, ip_hash),
  constraint yarnhub_auth_rate_failure_nonnegative check (failure_count >= 0)
);

create index if not exists yarnhub_auth_rate_blocked_idx
  on app_private.yarnhub_auth_rate_limits(blocked_until)
  where blocked_until is not null;

revoke all on app_private.yarnhub_auth_refresh_tokens from public;
revoke all on app_private.yarnhub_auth_rate_limits from public;
