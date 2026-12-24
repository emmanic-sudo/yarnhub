# YarnHub Neon authentication bridge

Test-branch-only custom auth service. It verifies the existing bcrypt verifier stored in app_private.yarnhub_auth_credentials using PostgreSQL pgcrypto crypt(), issues 15-minute RS256 access JWTs, and rotates opaque 30-day refresh tokens.

Neon Function secrets: JWT_PRIVATE_KEY_PEM (RSA private key PEM), REFRESH_TOKEN_PEPPER (random secret >=32 bytes).
Non-secret config: APP_ORIGINS (comma-separated exact origins), JWT_ISSUER, JWT_AUDIENCE=authenticated, JWT_KID.

Routes: POST /auth/login, POST /auth/refresh, POST /auth/logout (revokes the supplied refresh token), GET /.well-known/jwks.json.
The credential migration script must run first. This does not reset passwords or alter the Supabase source. Keep production on Supabase until Data API external-JWT configuration, frontend auth compatibility, RLS and end-to-end tests pass.
