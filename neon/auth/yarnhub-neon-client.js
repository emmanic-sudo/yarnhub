/*
 * Test-only combined YarnHub Neon client.
 * Requires a deployed Neon Data API configured for the same external JWT
 * issuer and a deployed yhauth Function. Never import on production pages yet.
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
import { createYarnHubNeonAuth } from "./yarnhub-neon-auth.js";

export function createYarnHubNeonClient({ authUrl, dataApiUrl, publishableKey,
  storageKey, fetchImpl, storage } = {}) {
  if (!dataApiUrl || !publishableKey) {
    throw new Error("Neon Data API URL and publishable key are required.");
  }
  const auth = createYarnHubNeonAuth({ baseUrl: authUrl, storageKey, fetchImpl, storage });
  const db = createClient(dataApiUrl, publishableKey, {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
      detectSessionInUrl: false
    },
    accessToken: () => auth.getAccessToken()
  });
  return Object.freeze({
    auth: auth.auth,
    db,
    getAccessToken: auth.getAccessToken,
    destroy: auth.destroy
  });
}
