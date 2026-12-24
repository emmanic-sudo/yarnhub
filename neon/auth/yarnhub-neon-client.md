# YarnHub Neon client (test-only)

`yarnhub-neon-client.js` combines the isolated custom auth adapter with the Supabase JS PostgREST query builder pointed at Neon's Data API. The returned object is `{ auth, db, getAccessToken, destroy }`: use `auth` for YarnHub sign-in/session/logout and `db.from(...)` / `db.rpc(...)` for database calls.

Initialize with explicit `authUrl`, `dataApiUrl`, and `publishableKey` values from the deployed Neon services. Do not put database credentials or signing secrets in browser code. The Data API key is a public client key only; authorization must be enforced by JWT verification, SQL grants, and RLS. The custom auth adapter supplies the JWT through Supabase JS's `accessToken` callback; Supabase Auth endpoints are disabled in this client.

This does not emulate `supabase.functions`, Storage, or Realtime. Replace those integrations separately. It is not imported by the live site. Current Neon status: no `yhauth` Function deployed and Data API disabled, so this client cannot connect yet.
