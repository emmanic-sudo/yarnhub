# YarnHub client compatibility plan for Neon

## Decision

Keep the existing YarnHub page code on the Supabase JS query-builder API initially, but point its database transport at Neon's PostgREST-compatible Data API. Do not replace the whole site with a new query layer in one pass.

This is a compatibility migration, not a claim that Neon implements Supabase Auth, Edge Functions, Storage, or Realtime.

## Required architecture

1. **Identity bridge** — the custom YarnHub Function verifies the imported bcrypt verifier and issues short-lived RS256 access JWTs plus rotating opaque refresh tokens. The signing private key and refresh pepper remain Function secrets.
2. **Neon Data API** — provision with the external-JWKS provider only after the Function's JWKS endpoint is deployed and verified. Expected JWT audience: `authenticated`; role claim path: `$.role`; exposed schema: `public` only; anonymous role: `anon`; CORS: exact YarnHub origins. Do not enable default grants.
3. **Database authorization** — explicitly grant only required table/function privileges to `authenticated`, port and test RLS policies, and keep `app_private` inaccessible through the Data API.
4. **Browser client** — use a single shared adapter module. It must:
   - obtain and persist the custom access/refresh session;
   - refresh before expiry and serialize concurrent refreshes;
   - revoke refresh tokens on logout;
   - provide the existing `getSession` and `onAuthStateChange` behavior;
   - inject the current access JWT into the Supabase JS Data API client through its supported `accessToken` callback;
   - preserve existing `.from()` and `.rpc()` call sites where PostgREST semantics match.
5. **Non-database services** — replace every `supabase.functions.invoke`, `supabase.storage`, and `supabase.channel` dependency with explicit Neon Function / object-storage / realtime integrations. Do not silently route these through Data API.
6. **Account recovery and registration** — separately migrate signup, email recovery and verification. Do not leave forms pointing to the old Supabase project once cutover is approved.

## Current frontend methods confirmed

The current shared client and login/logout pages use:
- `auth.getSession()`
- `auth.setSession()`
- `auth.onAuthStateChange()`
- `auth.signOut({scope:"local"})`
- `auth.resetPasswordForEmail()`
- `functions.invoke("username-login")`
- `functions.invoke("bonus-credit")`
- `.from(...)` and `.rpc(...)`

The current login page also redirects to the dashboard after setting the Supabase session. That behavior must be preserved by the adapter.

## Important compatibility rules

- Do not call Supabase Auth endpoints with the custom YarnHub JWT; they are not valid GoTrue sessions.
- Do not pass a browser-supplied role or owner flag into JWT claims. The database must remain authoritative for staff/owner status.
- Do not expose the credential vault or refresh-token tables in the Data API.
- Do not set broad default grants. Start with no anonymous data access and add per-table grants only after RLS review.
- A custom refresh token must never be placed in logs, URLs, or analytics.
- Keep the live frontend on Supabase until the full acceptance suite passes.

## Gate before frontend cutover

The owner credential has to be securely imported first. The Function must be deployed with secrets set out-of-band. Its login, refresh, refresh-replay, logout/revocation and JWKS endpoints must pass tests. Then provision external-JWT Data API, port grants/RLS, and test the shared adapter on a test hostname. Registration, recovery, uploads, realtime, chat, inbox, farm, wallet, and owner tools must be verified before production changes.
