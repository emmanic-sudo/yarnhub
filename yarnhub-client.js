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
    detectSessionInUrl: true,
    flowType: "pkce"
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

export function getYarnHubSession(timeoutMs = 15000) {
  return withYarnHubTimeout(supabase.auth.getSession(), "Sign-in check", timeoutMs);
}
