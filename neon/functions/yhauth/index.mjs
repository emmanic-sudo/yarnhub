import { createHash, createHmac, createPublicKey, randomBytes, sign as rsaSign } from "node:crypto";
import pg from "pg";

const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 5 });
const origins = (process.env.APP_ORIGINS || "").split(",").map(x => x.trim()).filter(Boolean);
const issuer = process.env.JWT_ISSUER || "https://yarnhub-auth.neon";
const audience = process.env.JWT_AUDIENCE || "authenticated";
const kid = process.env.JWT_KID || "yarnhub-test-1";
const privateKey = process.env.JWT_PRIVATE_KEY_PEM;
const pepper = process.env.REFRESH_TOKEN_PEPPER;

const sha = value => createHash("sha256").update(value).digest("hex");
const tokenHash = value => createHmac("sha256", pepper).update(value).digest("hex");
const b64 = value => Buffer.from(value).toString("base64url");
const allowed = origin => origins.includes(origin);
function response(body, status, origin) {
  return new Response(JSON.stringify(body), { status, headers: {
    "Content-Type": "application/json", "Cache-Control": "no-store", "Vary": "Origin",
    "Access-Control-Allow-Origin": allowed(origin) ? origin : "null",
    "Access-Control-Allow-Methods": "GET,POST,OPTIONS",
    "Access-Control-Allow-Headers": "content-type,authorization"
  }});
}
function accessToken(user) {
  const now = Math.floor(Date.now() / 1000);
  const h = b64(JSON.stringify({ alg: "RS256", typ: "JWT", kid }));
  const p = b64(JSON.stringify({ iss: issuer, aud: audience, sub: user.id, role: "authenticated",
    email: user.email || undefined, user_metadata: { username: user.username },
    app_metadata: { provider: "yarnhub", providers: ["yarnhub"] }, iat: now, exp: now + 900 }));
  const input = h + "." + p;
  return input + "." + rsaSign("RSA-SHA256", Buffer.from(input), privateKey).toString("base64url");
}
function jwks() {
  const key = createPublicKey(privateKey).export({ format: "jwk" });
  return { keys: [{ ...key, kid, alg: "RS256", use: "sig" }] };
}
const ipHash = req => sha(req.headers.get("x-forwarded-for") || req.headers.get("cf-connecting-ip") || "unknown");
const uaHash = req => sha(req.headers.get("user-agent") || "unknown");

async function login(req) {
  const origin = req.headers.get("origin") || "";
  if (!allowed(origin)) return response({ error: "Origin not allowed" }, 403, origin);
  if (!privateKey || !pepper || !process.env.DATABASE_URL) return response({ error: "Authentication service is not configured" }, 503, origin);
  let body;
  try { body = await req.json(); } catch { return response({ error: "Invalid request" }, 400, origin); }
  const username = String(body.username || "").trim().toLowerCase();
  const password = String(body.password || "");
  if (!/^[a-z][a-z0-9_-]{3,19}$/.test(username) || !password || password.length > 256)
    return response({ error: "Incorrect UserID or password." }, 401, origin);

  const client = await pool.connect();
  try {
    await client.query("begin");
    const subject = sha(username), ip = ipHash(req);
    const lim = await client.query("select failure_count,window_started_at,blocked_until from app_private.yarnhub_auth_rate_limits where subject_hash=$1 and ip_hash=$2 for update", [subject, ip]);
    if (lim.rows[0]?.blocked_until && new Date(lim.rows[0].blocked_until) > new Date()) {
      await client.query("rollback");
      return response({ error: "Too many attempts. Try again later." }, 429, origin);
    }
    const found = await client.query(
      "select c.user_id::text as id,c.username,c.recovery_email as email,(crypt($2,c.password_hash)=c.password_hash) as ok from app_private.yarnhub_auth_credentials c join public.profiles p on p.id=c.user_id where lower(c.username)=lower($1) and c.is_enabled=true and c.hash_scheme='bcrypt' limit 1",
      [username, password]);
    const user = found.rows[0];
    if (!user?.ok) {
      await client.query(
        "insert into app_private.yarnhub_auth_rate_limits(subject_hash,ip_hash,window_started_at,failure_count,blocked_until,updated_at) values($1,$2,now(),1,null,now()) on conflict(subject_hash,ip_hash) do update set failure_count=case when app_private.yarnhub_auth_rate_limits.window_started_at < now()-interval '15 minutes' then 1 else app_private.yarnhub_auth_rate_limits.failure_count+1 end,window_started_at=case when app_private.yarnhub_auth_rate_limits.window_started_at < now()-interval '15 minutes' then now() else app_private.yarnhub_auth_rate_limits.window_started_at end,blocked_until=case when app_private.yarnhub_auth_rate_limits.failure_count+1 >= 8 then now()+interval '15 minutes' else null end,updated_at=now()",
        [subject, ip]);
      await client.query("commit");
      return response({ error: "Incorrect UserID or password." }, 401, origin);
    }
    await client.query("delete from app_private.yarnhub_auth_rate_limits where subject_hash=$1 and ip_hash=$2", [subject, ip]);
    const refresh = randomBytes(48).toString("base64url"), family = randomBytes(16).toString("hex");
    await client.query("insert into app_private.yarnhub_auth_refresh_tokens(user_id,token_hash,family_id,expires_at,user_agent_hash,ip_hash) values($1::uuid,$2,$3::uuid,now()+interval '30 days',$4,$5)",
      [user.id, tokenHash(refresh), family, uaHash(req), ip]);
    await client.query("commit");
    const now = Math.floor(Date.now()/1000);
    return response({ user: { id:user.id, username:user.username, email:user.email }, session: {
      access_token: accessToken(user), refresh_token: refresh, token_type:"bearer", expires_in:900, expires_at:now+900
    }}, 200, origin);
  } catch (e) {
    await client.query("rollback").catch(()=>{});
    console.error("YarnHub auth login error", e?.message || "unknown");
    return response({ error:"Unable to sign in right now." }, 500, origin);
  } finally { client.release(); }
}

async function refresh(req) {
  const origin = req.headers.get("origin") || "";
  if (!allowed(origin)) return response({ error:"Origin not allowed" }, 403, origin);
  if (!privateKey || !pepper) return response({ error:"Authentication service is not configured" }, 503, origin);
  let body;
  try { body = await req.json(); } catch { return response({ error:"Invalid request" }, 400, origin); }
  const old = String(body.refresh_token || "");
  if (old.length < 40 || old.length > 200) return response({ error:"Invalid session" }, 401, origin);
  const client = await pool.connect();
  try {
    await client.query("begin");
    const q = await client.query(
      "select r.id as token_id,r.user_id::text as id,r.family_id,r.expires_at,r.used_at,r.revoked_at,c.username,c.recovery_email as email from app_private.yarnhub_auth_refresh_tokens r join app_private.yarnhub_auth_credentials c on c.user_id=r.user_id and c.is_enabled=true where r.token_hash=$1 for update",
      [tokenHash(old)]);
    const row = q.rows[0];
    if (!row || row.revoked_at || row.used_at || new Date(row.expires_at) <= new Date()) {
      if (row?.family_id) await client.query("update app_private.yarnhub_auth_refresh_tokens set revoked_at=coalesce(revoked_at,now()) where family_id=$1::uuid", [row.family_id]);
      await client.query("commit");
      return response({ error:"Session expired. Please sign in again." }, 401, origin);
    }
    const next = randomBytes(48).toString("base64url");
    const ins = await client.query("insert into app_private.yarnhub_auth_refresh_tokens(user_id,token_hash,family_id,expires_at,user_agent_hash,ip_hash) values($1::uuid,$2,$3::uuid,now()+interval '30 days',$4,$5) returning id",
      [row.id, tokenHash(next), row.family_id, uaHash(req), ipHash(req)]);
    await client.query("update app_private.yarnhub_auth_refresh_tokens set used_at=now(),replaced_by=$2 where id=$1", [row.token_id, ins.rows[0].id]);
    await client.query("commit");
    const now = Math.floor(Date.now()/1000);
    return response({ user:{id:row.id,username:row.username,email:row.email}, session:{
      access_token:accessToken(row),refresh_token:next,token_type:"bearer",expires_in:900,expires_at:now+900
    }}, 200, origin);
  } catch (e) {
    await client.query("rollback").catch(()=>{});
    console.error("YarnHub auth refresh error", e?.message || "unknown");
    return response({ error:"Unable to refresh session." }, 500, origin);
  } finally { client.release(); }
}


async function logout(req) {
  const origin = req.headers.get("origin") || "";
  if (!allowed(origin)) return response({ error:"Origin not allowed" }, 403, origin);
  if (!pepper || !process.env.DATABASE_URL) return response({ error:"Authentication service is not configured" }, 503, origin);
  let body;
  try { body = await req.json(); } catch { return response({ error:"Invalid request" }, 400, origin); }
  const refresh = String(body.refresh_token || "");
  if (refresh.length < 40 || refresh.length > 200) return response({ error:"Invalid session" }, 400, origin);
  try {
    await pool.query(
      "update app_private.yarnhub_auth_refresh_tokens set revoked_at=coalesce(revoked_at,now()) where token_hash=$1",
      [tokenHash(refresh)]
    );
    return response({ ok:true }, 200, origin);
  } catch (e) {
    console.error("YarnHub auth logout error", e?.message || "unknown");
    return response({ error:"Unable to end session right now." }, 500, origin);
  }
}

export default {
  async fetch(req) {
    const url = new URL(req.url), origin = req.headers.get("origin") || "";
    if (req.method === "OPTIONS") return new Response(null, { status:204, headers:{
      "Access-Control-Allow-Origin":allowed(origin)?origin:"null",
      "Access-Control-Allow-Methods":"GET,POST,OPTIONS",
      "Access-Control-Allow-Headers":"content-type,authorization", "Vary":"Origin"
    }});
    if (url.pathname === "/.well-known/jwks.json" && req.method === "GET")
      return privateKey ? response(jwks(), 200, origin) : response({error:"Not configured"},503,origin);
    if (url.pathname === "/auth/login" && req.method === "POST") return login(req);
    if (url.pathname === "/auth/refresh" && req.method === "POST") return refresh(req);\n    if (url.pathname === "/auth/logout" && req.method === "POST") return logout(req);
    return response({error:"Not found"},404,origin);
  }
};
