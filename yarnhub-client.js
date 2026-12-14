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
