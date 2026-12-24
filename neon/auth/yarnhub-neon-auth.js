/*
 * YarnHub's isolated Neon authentication client.
 * Opt-in only: this does not replace the production Supabase client or
 * implement the database/Data API transport.
 */
const DEFAULT_STORAGE_KEY = "yarnhub.neon.test.session.v1";
const REFRESH_SKEW_SECONDS = 60;

function normalizeBaseUrl(value) {
  const url = new URL(String(value || ""));
  if (url.protocol !== "https:" && url.hostname !== "localhost" && url.hostname !== "127.0.0.1") {
    throw new Error("The Neon authentication endpoint must use HTTPS.");
  }
  return url.href.replace(/\/+$/, "");
}
function makeError(message, status = 0) {
  const error = new Error(message || "YarnHub authentication request failed.");
  error.status = status;
  return error;
}

export function createYarnHubNeonAuth({ baseUrl, storageKey = DEFAULT_STORAGE_KEY,
  fetchImpl = globalThis.fetch?.bind(globalThis), storage = globalThis.sessionStorage } = {}) {
  if (!baseUrl) throw new Error("Set the Neon authentication Function URL before creating the test client.");
  if (typeof fetchImpl !== "function") throw new Error("Fetch is not available in this browser.");
  if (!storage) throw new Error("Session storage is unavailable in this browser.");
  const endpoint = normalizeBaseUrl(baseUrl);
  const listeners = new Set();
  let session = null, refreshPromise = null, refreshTimer = null, destroyed = false;

  function emit(event) {
    const snapshot = session ? structuredClone(session) : null;
    for (const listener of listeners) {
      try { listener(event, snapshot); } catch (error) { console.warn("YarnHub auth listener:", error); }
    }
  }
  function scheduleRefresh() {
    if (refreshTimer) clearTimeout(refreshTimer);
    refreshTimer = null;
    if (!session?.expires_at || destroyed) return;
    const delay = Math.max(1000, (session.expires_at - Math.floor(Date.now() / 1000) - REFRESH_SKEW_SECONDS) * 1000);
    refreshTimer = setTimeout(() => { void refreshSession().catch(error => console.warn("YarnHub session refresh:", error.message)); }, delay);
  }
  function save(next) {
    session = next || null;
    if (session) storage.setItem(storageKey, JSON.stringify(session));
    else storage.removeItem(storageKey);
    scheduleRefresh();
  }
  try {
    const value = JSON.parse(storage.getItem(storageKey) || "null");
    if (value?.access_token && value?.refresh_token && Number.isFinite(value.expires_at)) session = value;
    else storage.removeItem(storageKey);
  } catch { storage.removeItem(storageKey); }
  scheduleRefresh();

  async function request(path, body) {
    const response = await fetchImpl(endpoint + path, {
      method: "POST", mode: "cors", credentials: "omit", cache: "no-store",
      headers: { "Content-Type": "application/json" }, body: JSON.stringify(body)
    });
    let result = {};
    try { result = await response.json(); } catch {}
    if (!response.ok) throw makeError(result.error || "YarnHub authentication request failed.", response.status);
    return result;
  }
  async function refreshSession() {
    if (refreshPromise) return refreshPromise;
    if (!session?.refresh_token) throw makeError("Your session has expired. Please sign in again.", 401);
    const oldRefreshToken = session.refresh_token;
    refreshPromise = (async () => {
      try {
        const result = await request("/auth/refresh", { refresh_token: oldRefreshToken });
        if (!result.session?.access_token || !result.session?.refresh_token || !result.user)
          throw makeError("The authentication service returned an incomplete session.");
        save({ ...result.session, user: result.user });
        emit("TOKEN_REFRESHED");
        return session;
      } catch (error) {
        save(null);
        emit("SIGNED_OUT");
        throw error;
      } finally { refreshPromise = null; }
    })();
    return refreshPromise;
  }

  const auth = {
    async signInWithPassword({ username, password } = {}) {
      try {
        const result = await request("/auth/login", { username, password });
        if (!result.session?.access_token || !result.session?.refresh_token || !result.user)
          throw makeError("The authentication service returned an incomplete session.");
        save({ ...result.session, user: result.user });
        emit("SIGNED_IN");
        return { data: { user: result.user, session }, error: null };
      } catch (error) { return { data: { user: null, session: null }, error }; }
    },
    async getSession() {
      try {
        if (session && session.expires_at <= Math.floor(Date.now() / 1000) + REFRESH_SKEW_SECONDS) await refreshSession();
        return { data: { session: session ? structuredClone(session) : null }, error: null };
      } catch (error) { return { data: { session: null }, error }; }
    },
    async getUser() {
      const result = await this.getSession();
      return { data: { user: result.data.session?.user || null }, error: result.error };
    },
    async signOut() {
      const refreshToken = session?.refresh_token;
      try { if (refreshToken) await request("/auth/logout", { refresh_token: refreshToken }); }
      finally { save(null); emit("SIGNED_OUT"); }
      return { error: null };
    },
    onAuthStateChange(callback) {
      if (typeof callback !== "function") throw new TypeError("A callback is required.");
      listeners.add(callback);
      return { data: { subscription: { unsubscribe: () => listeners.delete(callback) } } };
    }
  };
  async function getAccessToken() {
    if (!session) return null;
    if (session.expires_at <= Math.floor(Date.now() / 1000) + REFRESH_SKEW_SECONDS) await refreshSession();
    return session?.access_token || null;
  }
  function destroy() {
    destroyed = true;
    if (refreshTimer) clearTimeout(refreshTimer);
    refreshTimer = null;
    listeners.clear();
  }
  return Object.freeze({ auth, getAccessToken, destroy });
}
