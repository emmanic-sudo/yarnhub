import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";

const SUPABASE_URL = "https://ylikssojlqsbgrglcrdr.supabase.co";
const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA";

/*
 * One Supabase client per page. Import this module wherever YarnHub data
 * or authentication is needed so dashboard modules share the same auth
 * instance and browser session coordinator.
 */
export const supabase = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
  auth: {
    autoRefreshToken: true,
    persistSession: true,
    detectSessionInUrl: true
  }
});

/* Apply active Premium nickname colours to profile links across YarnHub. */
const nicknameColorApplied = new WeakSet();
let nicknameScanQueued = false;
async function applyPremiumNicknameColors() {
  nicknameScanQueued = false;
  const links = [...document.querySelectorAll('a[href*="profile.html?username="]')]
    .filter(link => !nicknameColorApplied.has(link));
  if (!links.length) return;
  const targets = links.map(link => {
    try {
      const url = new URL(link.href, location.href);
      return { link, username: (url.searchParams.get("username") || "").trim().toLowerCase() };
    } catch { return { link, username: "" }; }
  }).filter(item => item.username);
  if (!targets.length) return;
  const usernames = [...new Set(targets.map(item => item.username))];
  const { data: profiles } = await supabase.from("profiles").select("id,username").in("username", usernames);
  const ids = profiles || [];
  if (!ids.length) return;
  const { data: colors, error } = await supabase.rpc("yarnhub_get_nickname_colors", {
    p_user_ids: ids.map(profile => profile.id)
  });
  if (error) return;
  const colorByUsername = new Map();
  const usernameById = new Map(ids.map(profile => [profile.id, profile.username]));
  (colors || []).forEach(item => colorByUsername.set(usernameById.get(item.user_id), item.nickname_color));
  targets.forEach(({ link, username }) => {
    nicknameColorApplied.add(link);
    const color = colorByUsername.get(username);
    if (color && /^#[0-9a-f]{6}$/i.test(color)) link.style.color = color;
  });
}
function queuePremiumNicknameColorScan() {
  if (nicknameScanQueued) return;
  nicknameScanQueued = true;
  window.setTimeout(() => void applyPremiumNicknameColors(), 80);
}
if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", queuePremiumNicknameColorScan, { once: true });
} else {
  queuePremiumNicknameColorScan();
}
if (typeof MutationObserver !== "undefined" && document.body) {
  new MutationObserver(queuePremiumNicknameColorScan).observe(document.body, { childList: true, subtree: true });
}

export function withYarnHubTimeout(promise, label = "YarnHub request", timeoutMs = 12000) {
  let timeoutId;
  const timeout = new Promise((_, reject) => {
    timeoutId = window.setTimeout(() => {
      reject(new Error(label + " timed out. Please check your connection and try again."));
    }, timeoutMs);
  });
  return Promise.race([promise, timeout]).finally(() => window.clearTimeout(timeoutId));
}


/*
 * Site-wide active-time tracker. A 30-minute gap is treated as a grace
 * period and credited as online time when the member returns. The database
 * caps each gap at 1,800 seconds and keeps the exact tracking internal.
 */
let rankHeartbeatTimer = null;
let rankHeartbeatBusy = false;

async function sendYarnHubRankHeartbeat(sessionOverride = null) {
  if (rankHeartbeatBusy || document.visibilityState !== "visible") return;
  rankHeartbeatBusy = true;
  try {
    const session = sessionOverride || (await supabase.auth.getSession()).data?.session;
    if (!session?.user) return;
    const { error } = await supabase.rpc("yarnhub_rank_heartbeat");
    if (error) console.warn("YarnHub active-time tracker:", error.message);
    const file = location.pathname.split("/").pop().toLowerCase();
    const page = window.yarnhubActivityContext?.page || (
      file === "private-chat.html" ? "private_chat" :
      file === "inbox.html" ? "inbox" :
      file.includes("club") ? "clubs" :
      file.includes("forum") ? "forum" :
      file === "profile.html" ? "profile" :
      file.includes("game") || file.includes("chat-poker") || file.includes("chat-cricket") ? "games" :
      file === "settings.html" || file === "premium-features.html" ? "settings" :
      file.includes("download") ? "downloads" :
      file === "dashboard.html" ? "dashboard" : "other"
    );
    const { error: activityError } = await supabase.rpc("yarnhub_set_member_activity", {
      p_page: page,
      p_conversation_id: window.yarnhubActivityContext?.conversationId || null
    });
    if (activityError) console.warn("YarnHub activity status:", activityError.message);
  } catch (error) {
    console.warn("YarnHub active-time tracker:", error?.message || error);
  } finally {
    rankHeartbeatBusy = false;
  }
}

function startYarnHubRankHeartbeat(session) {
  if (!session?.user) return;
  if (!rankHeartbeatTimer) {
    rankHeartbeatTimer = window.setInterval(() => sendYarnHubRankHeartbeat(), 10000);
  }
  void sendYarnHubRankHeartbeat(session);
}

function stopYarnHubRankHeartbeat() {
  if (rankHeartbeatTimer) window.clearInterval(rankHeartbeatTimer);
  rankHeartbeatTimer = null;
}

supabase.auth.onAuthStateChange((_event, session) => {
  if (session?.user) {
    // Defer the RPC until the auth callback has returned.
    window.setTimeout(() => startYarnHubRankHeartbeat(session), 0);
  } else {
    stopYarnHubRankHeartbeat();
  }
});

supabase.auth.getSession().then(({ data, error }) => {
  if (!error && data?.session) startYarnHubRankHeartbeat(data.session);
}).catch(error => console.warn("YarnHub active-time tracker:", error?.message || error));

document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") void sendYarnHubRankHeartbeat();
});
window.addEventListener("pagehide", stopYarnHubRankHeartbeat);
window.addEventListener("pageshow", () => {
  if (document.visibilityState === "visible") {
    supabase.auth.getSession().then(({ data }) => {
      if (data?.session) startYarnHubRankHeartbeat(data.session);
    }).catch(() => {});
  }
});

export function getYarnHubSession(timeoutMs = 15000) {
  return withYarnHubTimeout(supabase.auth.getSession(), "Sign-in check", timeoutMs);
}
