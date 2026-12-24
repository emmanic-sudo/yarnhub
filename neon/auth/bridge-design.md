# YarnHub password-preserving authentication bridge

Status: design validated against the live project configuration; implementation is not deployed.

## Confirmed facts

- Neon project: `floral-mouse-05237392`, branch: `br-sparkling-leaf-boeimrgg`, database: `neondb`.
- The project region is `aws-us-east-2`. This region is supported by Neon Functions.
- The existing site is a static frontend. It imports `@supabase/supabase-js` from `yarnhub-client.js` and uses Supabase Auth sessions throughout the application.
- Login currently calls the Supabase Edge Function `username-login`. That function maps username to profile UUID, retrieves the user's email with the Supabase admin API, then calls `signInWithPassword`.
- Existing Supabase credentials are bcrypt-based. Neon Managed Better Auth cannot directly import these hashes.
- Neon contains `app_private.yarnhub_auth_credentials` with fields for user UUID, username, recovery email, password hash, hash scheme, source, import timestamp, credential version, and enabled status. It currently has no imported password hashes.
- The owner's profile is present as a schema/data smoke test. This does not mean the rest of the member data or credentials have been migrated.

## Selected approach: custom username/password bridge + external JWT

1. A Neon Function exposes `POST /auth/login` and `GET /.well-known/jwks.json`.
2. Login normalizes the UserID, applies rate limiting, looks up the matching credential row, and verifies the supplied password against the imported bcrypt hash using PostgreSQL pgcrypto's bcrypt-compatible `crypt()` verifier. The Neon branch has passed a dummy bcrypt round-trip check; the real owner verifier is not imported yet. Passwords and hashes must never be logged.
3. On success, the function issues a short-lived RS256 JWT containing the stable Supabase user UUID as `sub`, a dedicated audience, issuer, expiry, and a restricted database role claim. Refresh tokens must be opaque, hashed at rest, rotated on use, and revocable.
4. The JWKS endpoint publishes only the matching public key. The private signing key remains a Neon Function secret and is never stored in Git.
5. Neon Data API is provisioned with the external JWT provider and the JWKS URL only after the Function is deployed and its JWKS endpoint is verified. No anonymous grants and no broad default grants.
6. Frontend session integration is implemented only after login, refresh, logout, expiry, and RLS checks pass on the isolated branch.

## Required Function configuration (secrets; do not commit values)

- `JWT_PRIVATE_KEY_PEM`: PEM-encoded RSA private key.
- `REFRESH_TOKEN_PEPPER`: random secret (at least 32 bytes) used to HMAC refresh tokens before storage.
- `APP_ORIGINS`: exact comma-separated YarnHub origins; no wildcard in production.
- `JWT_ISSUER`: exact issuer URL for this YarnHub auth service.
- `JWT_AUDIENCE`: dedicated YarnHub application audience (defaults to `authenticated`).
- `JWT_KID`: key identifier published in JWKS.
- Database access is provided by Neon Function's branch-scoped `DATABASE_URL`.

## Security requirements

- Do not accept a username/email supplied by the browser as proof of identity.
- Do not return or expose password hashes, recovery emails, signing keys, or refresh-token hashes.
- Use constant-time password verification where supported; return the same error for unknown users and wrong passwords.
- Add per-IP and per-account throttling, bounded request bodies, strict CORS, and generic auth errors.
- Keep credential rows in `app_private`; never expose that schema through the Data API.
- Do not enable Data API default grants. Explicitly grant only required operations after RLS policies are ported and reviewed.
- Preserve UUIDs so existing profile and foreign-key relationships remain stable.
- Never disable, overwrite, or delete source Supabase accounts during testing.
- Do not force password resets. If hashes cannot be exported safely, stop and report the blocker rather than silently changing the login method.

## Current blockers / gates

- Securely transferring the source bcrypt hashes into Neon is not yet completed. The Neon credential table is empty.
- The Supabase source project is read-only for SQL writes. A read-only export path or provider-supported credential export is required; do not attempt to bypass the restriction.
- The current website still expects Supabase Auth access and refresh tokens. A tested compatibility/session adapter is required before changing the frontend.
- The current Function source implements refresh-token rotation/replay revocation, logout revocation, rate limiting, and JWKS, but it has not been deployed or tested against a real account.
- Live audit: all 86 public application tables have RLS disabled and zero policies. Do not enable the Data API or default grants until source functions and RLS policies have been ported and tested.
- No Neon Function or external Data API provider has been deployed/configured yet.
- The JWT claim compatibility schema (`auth.uid()`, `auth.role()`, `auth.jwt()`) and the policy helper functions referenced by source RLS are now installed on the Neon branch.
- All 86 public application tables have RLS enabled and all 156 source public policies are installed. Authenticated-owner, cross-user isolation, and anonymous profile-denial smoke tests passed.
- Data API must be provisioned with `auth_provider='external'`, the deployed JWKS URL, `skip_auth_schema=true`, `add_default_grants=false`, and only `public` in `db_schemas`; do not expose `app_private`, `auth`, or `storage` as API schemas.

## Acceptance tests before any cutover

- Correct existing UserID/password signs in without reset.
- Incorrect password and unknown UserID return indistinguishable errors.
- Refresh rotates tokens; replayed refresh tokens fail.
- Logout revokes refresh token.
- Expired, malformed, wrong-issuer, and wrong-audience JWTs are rejected.
- Each member can read/write only rows allowed by the ported RLS policies.
- Owner/admin privileges are mapped from trusted database data, never from browser-supplied claims.
- Registration, account recovery, dashboard, inbox, chat, farm, wallet, RPS, and profile flows work on the Neon test branch.
- Production frontend and Supabase remain unchanged until all tests pass.
