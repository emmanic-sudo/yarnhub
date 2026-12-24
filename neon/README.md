# YarnHub Neon migration

## Target
- Neon project: `floral-mouse-05237392`
- Branch: `br-sparkling-leaf-boeimrgg` (production branch; the website has not been pointed at it)
- Database: `neondb`
- Application code work is isolated on Git branch: `neon-migration-foundation`

## Completed
- Created the core YarnHub database table structures: 128 tables across `public` and `app_private`.
- Added 97 foreign-key constraints. One source relationship is intentionally omitted because the referenced columns do not have a matching unique constraint in the source metadata.
- Added sequence defaults for the two economy audit tables.
- Added a trigger to maintain the generated member-day points total.
- Added a restricted `app_private.yarnhub_auth_credentials` vault table for a future server-only credential migration.
- Committed reproducible schema SQL at `neon/migrations/0001_core_schema.sql`.
- Kept 31 Football Arena/YHBet tables out of the core migration.
- Copied the owner's profile row as the initial smoke-test profile.

## Not migrated / not enabled
- Member data in the 127 other core tables has not been copied.
- Password hashes have not been imported; the credential vault is empty. A local, owner-only transfer script is now available at `scripts/migrate-owner-credential.mjs`. It reads the source bcrypt verifier and writes it directly to the Neon test branch without printing the hash or changing the source account. It must be run locally with `SUPABASE_DB_URL` and `NEON_DATABASE_URL`; neither secret should be shared in chat.
- The 282 source database routines, 68 triggers, RLS policies, storage, scheduled jobs and realtime behavior have not been ported.
- Neon Data API has not been enabled.
- No website client, login, registration or production configuration has been switched.

## Authentication decision
The target Neon branch uses Managed Better Auth. Neon's current Supabase migration documentation explicitly says Managed Better Auth cannot import Supabase bcrypt password hashes. The older Stack-based Neon Auth flow that supported hash import is legacy and unavailable for new projects.

Therefore, preserving existing passwords requires a custom server-side bridge that verifies the existing bcrypt hashes and issues sessions accepted by the new data API. A secure owner-only local credential transfer script is prepared, but it has not been run. The login/session bridge and frontend adapter are not yet deployed. Do not enable production login or force password resets until those pieces are implemented and tested.

## Safety rules
- Keep Supabase as the source of truth until a verified cutover.
- Do not change the live site's Supabase configuration during migration.
- Do not expose password hashes, database URLs, service keys or auth secrets.
- Do not remove source data or disable the current project.

## Test authentication bridge code

- Function source: `neon/functions/yhauth/index.mjs`
- Isolated test page: `neon/auth-test.html` (only tests the auth endpoint; it does not sign into the live dashboard)
- Dependency manifest: `neon/functions/yhauth/package.json`
- Routes: `POST /auth/login`, `POST /auth/refresh`, `GET /.well-known/jwks.json`
- It verifies bcrypt with PostgreSQL `pgcrypto` and rotates opaque refresh tokens.
- The `pgcrypto` extension is enabled on the Neon test branch and a local bcrypt round-trip check passed.

The function has **not** been deployed. The Data API is still disabled and the credential vault currently contains zero imported credentials. The current YarnHub frontend still uses Supabase Auth; it cannot consume these custom JWTs through its existing `supabase.auth.setSession()` flow. A separate frontend auth/data adapter and complete RLS/Data API configuration are still required. Do not point the site at Neon yet.
