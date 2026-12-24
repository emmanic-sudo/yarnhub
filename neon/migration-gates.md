# Neon migration gate report

Updated: 2026-12-24
Target: project `floral-mouse-05237392`, branch `br-sparkling-leaf-boeimrgg`, database `neondb`.
Code branch: `neon-migration-foundation`.

## Verified live state

- 86/86 application tables in `public` have RLS enabled; all 156 source public policies were restored.
- JWT compatibility shims and policy helper functions are installed.
- Owner RLS smoke test passed: owner can read own profile, cannot read another profile; anonymous profile read returned zero rows.
- Owner platform role and owner profile are present in Neon.
- `app_private.yarnhub_auth_credentials` is still empty. No password verifier has been transferred.
- Neon Data API is disabled. The `yhauth` Function is not deployed. No Neon Functions are currently deployed.
- Neon Object Storage is enabled. All eight source bucket names have been provisioned on Neon with matching public/private access level:
  - Private: `inbox-media`, `yarnhub-profile-customization`
  - Public read: `yarnhub-avatars`, `yarnhub-birthday-photos`, `yarnhub-celebration-wishes`, `yarnhub-member-moments`, `yarnhub-official-badges`, `yarnhub-shouts`
- Bucket configuration is provisioned only. Source objects, file metadata, upload policies, and signed-URL behavior have NOT yet been migrated or tested.
- Neon Realtime is disabled.
- The repository contains 367 tracked files, including 240 HTML/JS/MJS files. The live frontend still imports Supabase in `yarnhub-client.js`; login still calls the Supabase `username-login` function and `auth.setSession()`. Registration still posts directly to Supabase Auth.
- Test-only Neon auth/client adapters and the `yhauth` Function source exist, but are not wired into production pages.
- The source database has 282 application functions (70 in `app_private`, 212 in `public`). A reviewed batch of 221 non-football YarnHub routines is now installed in Neon: 61 `app_private` routines and 160 `public` routines. Source EXECUTE grants were restored for `anon`/`authenticated` where applicable, and default PUBLIC EXECUTE was revoked for these migrated routines. The remaining 61 source routines include non-YarnHub public helpers and football/provider-dependent routines intentionally excluded from this core batch. The source also has 58 triggers across 34 tables (81 trigger-event rows); 40 source-derived non-football triggers are now installed, alongside one earlier Neon trigger (41 total). Seven source triggers remain outside this batch because they depend on the separate `private` schema, football/provider components, or routines/tables not yet migrated.
- Football Arena/YHBet data and services remain intentionally outside this core YarnHub migration scope.

## Cutover blockers

1. Transfer the existing owner bcrypt verifier securely and verify it with the Neon auth Function. Do not force a password reset.
2. Configure and deploy `yhauth` with its private signing key and refresh-token pepper through Neon secret management.
3. Port the remaining application functions and triggers in dependency-ordered batches. Preserve grants, SECURITY DEFINER semantics, explicit search_path, and caller identity checks; test business rules after each batch.
4. Configure the Neon Data API only after the external JWKS issuer is live. Do not expose `app_private`, `auth`, or `storage` as browser API schemas and do not enable default grants.
5. Migrate registration, login, session lifecycle, and every frontend data call. Supabase JS cannot use the custom JWT by simply calling `setSession()`; the current test adapter is not a production drop-in.
6. Migrate actual Storage objects, metadata, access rules, upload/download code, and signed URLs.
7. Choose and implement a Realtime replacement for chat/notifications before removing the current Supabase Realtime dependency.
8. Run full regression tests on the Neon branch before any production deployment or DNS/site cutover.

## Password preservation

The existing password can remain unchanged if the source bcrypt verifier is copied securely and the custom Neon verifier successfully authenticates it. The credential vault remains empty and no Neon login has been proven. Keep the existing Supabase production site untouched until the above gates pass.
