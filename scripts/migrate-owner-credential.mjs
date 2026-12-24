/**
 * Owner-only password verifier transfer from Supabase Auth to the YarnHub Neon test branch.
 * Run locally: npm install pg
 * SUPABASE_DB_URL='...' NEON_DATABASE_URL='...' node scripts/migrate-owner-credential.mjs
 * Never paste connection strings, passwords, or hashes into chat or logs.
 * Source is read-only; only the existing bcrypt verifier for this one account is copied.
 */
import pg from "pg";
const { Client } = pg;
const USER_ID = process.env.OWNER_USER_ID ?? "42a12d78-6831-4ea2-bd45-f1ada94d75e5";
const EXPECTED_USERNAME = "emmanic";
const sourceUrl = process.env.SUPABASE_DB_URL;
const targetUrl = process.env.NEON_DATABASE_URL;

if (!sourceUrl || !targetUrl || sourceUrl === targetUrl) {
  console.error("Set distinct SUPABASE_DB_URL and NEON_DATABASE_URL values. No changes made.");
  process.exit(1);
}
const source = new Client({ connectionString: sourceUrl, ssl: { rejectUnauthorized: true } });
const target = new Client({ connectionString: targetUrl, ssl: { rejectUnauthorized: true } });

try {
  await source.connect();
  await target.connect();
  const { rows } = await source.query(
    "select u.id, u.email, u.encrypted_password, p.username from auth.users u join public.profiles p on p.id=u.id where u.id=$1::uuid limit 2",
    [USER_ID],
  );
  if (rows.length !== 1) throw new Error("Expected exactly one source account.");
  const owner = rows[0];
  if (owner.username?.toLowerCase() !== EXPECTED_USERNAME) throw new Error("Owner UserID did not match.");
  if (typeof owner.encrypted_password !== "string" || !(owner.encrypted_password.startsWith("$2a$") || owner.encrypted_password.startsWith("$2b$") || owner.encrypted_password.startsWith("$2y$")) || owner.encrypted_password.length < 50) {
    throw new Error("Source credential is not a supported bcrypt verifier.");
  }

  await target.query("begin");
  try {
    const { rows: profiles } = await target.query(
      "select id from public.profiles where id=$1::uuid and lower(username)=$2 limit 1",
      [USER_ID, EXPECTED_USERNAME],
    );
    if (profiles.length !== 1) throw new Error("Matching owner profile is missing from Neon.");

    await target.query(
      "insert into app_private.yarnhub_auth_credentials (user_id,username,recovery_email,password_hash,hash_scheme,source_system,imported_at,credential_version,is_enabled) values ($1::uuid,$2,$3,$4,'bcrypt','supabase',now(),1,true) on conflict (user_id) do update set username=excluded.username,recovery_email=excluded.recovery_email,password_hash=excluded.password_hash,hash_scheme='bcrypt',source_system='supabase',imported_at=now(),credential_version=app_private.yarnhub_auth_credentials.credential_version+1,is_enabled=true",
      [owner.id, owner.username, owner.email, owner.encrypted_password],
    );
    await target.query("commit");
  } catch (error) {
    await target.query("rollback");
    throw error;
  }

  const { rows: verify } = await target.query(
    "select username,hash_scheme,source_system,is_enabled from app_private.yarnhub_auth_credentials where user_id=$1::uuid",
    [USER_ID],
  );
  if (verify.length !== 1 || verify[0].username !== EXPECTED_USERNAME ||
      verify[0].hash_scheme !== "bcrypt" || verify[0].source_system !== "supabase" ||
      verify[0].is_enabled !== true) throw new Error("Post-write verification failed.");

  console.log("Owner credential verifier copied to the Neon test branch.");
  console.log("Password unchanged; source account untouched; no credential values printed.");
} catch (error) {
  console.error("Credential migration stopped:", error.message);
  process.exitCode = 1;
} finally {
  await Promise.allSettled([source.end(), target.end()]);
}
