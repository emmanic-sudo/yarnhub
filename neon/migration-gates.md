# Neon migration gate report

Updated: 2026-12-24
Target: project `floral-mouse-05237392`, branch `br-sparkling-leaf-boeimrgg`, database `neondb`.
Code branch: `neon-migration-foundation`.

## Verified live state

- All 86 application tables in `public` now have row-level security enabled, with 156 source policies restored.
- JWT compatibility helpers (`auth.uid()`, `auth.role()`, `auth.jwt()`) and policy helper functions are installed.
- Explicit `anon` and `authenticated` NOLOGIN roles exist; table privileges are granted but row access is constrained by RLS.
- RLS smoke tests passed: the authenticated owner sees their own profile, a different profile is not visible, and anonymous users cannot read profiles.
- `app_private.yarnhub_auth_credentials` currently contains zero rows.
- The Neon Data API is not enabled.
- The `yhauth` Function is not deployed.
- The site frontend still imports the production Supabase client from `yarnhub-client.js`; the login page still invokes Supabase's `username-login` and then calls Supabase `auth.setSession()`.
- The isolated Neon auth adapter and combined Neon client exist, but are not wired into production pages.
- The owner profile row exists in Neon; that does not mean the password verifier or member data has been migrated.

## Security decision

Do not enable the Data API yet. Do not grant browser-facing roles access to `public`, and do not turn on the Data API's default grants. With 86 tables lacking RLS policies, enabling a browser-facing API now would expose data or create an unusable/insecure migration.

Do not blanket-enable RLS on all 86 tables either: that would deny application access until correct policies and helper functions are installed, and could break the app without reproducing Supabase's authorization model.

## Required migration sequence

1. Export the source database's application functions, triggers, grants, and RLS policies using a supported read-only export path. Preserve the source Supabase project unchanged.
2. Port remaining application functions and triggers. Review every SECURITY DEFINER function, its owner, search_path, and grants before applying. Core policy helpers and JWT identity shims are now installed.
3. The 156 public RLS policies are now restored and smoke-tested. Keep private credential and refresh-token tables outside the Data API exposed schemas.
4. Securely transfer the existing bcrypt verifier(s) with the local script `scripts/migrate-owner-credential.mjs`. The script reads the source verifier directly and does not print it. Run it locally with `SUPABASE_DB_URL` and `NEON_DATABASE_URL`; never paste either URL or any password/hash into chat.
5. Deploy the `yhauth` Function with the required secrets configured through Neon's secret manager. Required names used by the current source are `JWT_PRIVATE_KEY_PEM`, `REFRESH_TOKEN_PEPPER`, and config `APP_ORIGINS`, `JWT_ISSUER`, `JWT_AUDIENCE`, `JWT_KID`.
6. Verify login, refresh rotation, logout/revocation, JWKS, expiry, rate limiting, and RLS using the existing owner account before changing any production frontend import.
7. Only after those tests pass, connect the Neon Data API using the external JWKS provider and explicit grants, then migrate frontend data calls and remaining Supabase Functions/Storage/Realtime dependencies.

## Password preservation

The existing password does not need to be changed if its bcrypt verifier is transferred and the custom verifier passes a real login test. The verifier has not yet been transferred; the Neon credential vault is empty. No production login cutover has occurred.
