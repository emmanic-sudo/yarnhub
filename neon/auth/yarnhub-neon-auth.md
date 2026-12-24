# Neon browser authentication adapter (test-only)

This isolated module talks to the custom YarnHub Neon authentication Function. It is not wired into the production site.

After the Function is deployed, import `createYarnHubNeonAuth` from `yarnhub-neon-auth.js` and initialize it with `{ baseUrl: "https://YOUR-DEPLOYED-FUNCTION-URL" }`. Use `auth.signInWithPassword({ username, password })`, `auth.getSession()`, `auth.onAuthStateChange(callback)`, `auth.signOut()`, and `getAccessToken()`.

Safeguards: sessionStorage only (tab-scoped), no password persistence, refresh-token rotation, serialized concurrent refresh, logout revocation, HTTPS endpoint validation, no tokens or credentials logged. It does not provide database queries, registration, password recovery, uploads, realtime, or Edge Function compatibility.

Deployment gate: the Neon branch currently has no deployed `yhauth` Function and its Data API is disabled. Do not wire this into the production login page until the Function, secrets, owner credential import, JWKS, Data API, and authorization tests pass. The live YarnHub client remains Supabase.
