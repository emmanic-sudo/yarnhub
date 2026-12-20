import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function text(value: unknown): string | null {
  return typeof value === "string" && value.trim() ? value.trim() : null;
}

function numeric(value: unknown): number | null {
  if (value === null || value === undefined || value === "") return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
}

function normalizeSportmonksState(value: unknown): string {
  const state = String(value ?? "").trim().toLowerCase().replace(/[^a-z]+/g, " ").trim();
  if (/postpon/.test(state)) return "postponed";
  if (/cancel|canceled/.test(state)) return "cancelled";
  if (/abandon/.test(state)) return "abandoned";
  if (/finish|full time|^ft$|after extra|after penalties/.test(state)) return "finished";
  if (/penalt/.test(state)) return "penalties";
  if (/extra time/.test(state)) return "extra_time";
  if (/half time|halftime/.test(state)) return "half_time";
  if (/1st half|first half|2nd half|second half|live|in play|inplay/.test(state)) return "live";
  return "scheduled";
}


function mapSportmonksFixture(item: any) {
  const participants = Array.isArray(item?.participants) ? item.participants : [];
  const home = participants.find((p: any) =>
    String(p?.meta?.location || p?.location || "").toLowerCase() === "home"
  ) ?? participants[0];
  const away = participants.find((p: any) =>
    String(p?.meta?.location || p?.location || "").toLowerCase() === "away"
  ) ?? participants[1];
  const stateName = text(item?.state?.name) ?? text(item?.state_name) ?? "scheduled";
  const stateLower = stateName.toLowerCase();
  const scores = Array.isArray(item?.scores) ? item.scores : [];
  const current = scores.filter((s: any) =>
    String(s?.description || "").toUpperCase() === "CURRENT"
  );
  const homeScore = current.find((s: any) =>
    String(s?.score?.participant || s?.participant || "").toLowerCase() === "home"
  )?.score?.goals ?? null;
  const awayScore = current.find((s: any) =>
    String(s?.score?.participant || s?.participant || "").toLowerCase() === "away"
  )?.score?.goals ?? null;
  const league = item?.league ?? {};
  return {
    external_id: numeric(item?.id),
    competition_external_id: numeric(item?.league_id ?? league?.id),
    competition_name: text(league?.name) ?? text(item?.league_name) ?? "Football",
    country_name: text(league?.country?.name) ?? text(league?.country_name),
    home_team_external_id: numeric(home?.id),
    home_team_name: text(home?.name) ?? text(home?.short_code) ?? null,
    away_team_external_id: numeric(away?.id),
    away_team_name: text(away?.name) ?? text(away?.short_code) ?? null,
    starts_at: item?.starting_at_timestamp != null && numeric(item.starting_at_timestamp) !== null ? new Date(numeric(item.starting_at_timestamp)! * 1000).toISOString() : (text(item?.starting_at) ? new Date(String(item.starting_at).replace(" ", "T") + (String(item.starting_at).endsWith("Z") ? "" : "Z")).toISOString() : null),
    provider_state_id: numeric(item?.state_id),
    match_status: normalizeSportmonksState(stateName),
    home_score: numeric(homeScore),
    away_score: numeric(awayScore),
    is_live: ["live", "half_time", "extra_time", "penalties"].includes(normalizeSportmonksState(stateName)),
    provider_has_odds: Boolean(item?.has_odds),
    raw_data: item,
  };
}

async function fetchSportmonksCollection(token: string, path: string, include: string) {
  const endpoint = new URL(`https://api.sportmonks.com/v3/football/${path}`);
  endpoint.searchParams.set("include", include);
  const response = await fetch(endpoint, {
    headers: { Authorization: token, Accept: "application/json" },
    signal: AbortSignal.timeout(20000),
  });
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error(text(payload?.message) ?? "Sportmonks request failed");
    (error as any).status = response.status;
    throw error;
  }
  const rows = Array.isArray(payload?.data)
    ? payload.data
    : payload?.data && typeof payload.data === "object"
      ? Object.values(payload.data)
      : [];
  return rows;
}

async function fetchSportmonksMarketCatalogue(token: string) {
  const rows: any[] = [];
  for (let page = 1; page <= 20; page += 1) {
    const endpoint = new URL("https://api.sportmonks.com/v3/odds/markets");
    endpoint.searchParams.set("per_page", "50");
    endpoint.searchParams.set("page", String(page));
    const response = await fetch(endpoint, {
      headers: { Authorization: token, Accept: "application/json" },
      signal: AbortSignal.timeout(15000),
    });
    const payload = await response.json().catch(() => ({}));
    if (!response.ok) {
      const error = new Error(text(payload?.message) ?? "Sportmonks market catalogue request failed");
      (error as any).status = response.status;
      throw error;
    }
    if (Array.isArray(payload?.data)) rows.push(...payload.data);
    const hasMore = Boolean(payload?.pagination?.has_more ?? payload?.meta?.pagination?.has_more);
    if (!hasMore || !Array.isArray(payload?.data) || payload.data.length === 0) break;
  }
  return rows.slice(0, 1000);
}

async function fetchSportmonksOdds(token: string, fixtureId: number, live: boolean) {
  const path = live
    ? `odds/inplay/fixtures/${fixtureId}`
    : `odds/pre-match/fixtures/${fixtureId}`;
  const endpoint = new URL(`https://api.sportmonks.com/v3/football/${path}`);
  endpoint.searchParams.set("include", "market;bookmaker");
  const response = await fetch(endpoint, {
    headers: { Authorization: token, Accept: "application/json" },
    signal: AbortSignal.timeout(12000),
  });
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) {
    return { rows: [], status: response.status, error: text(payload?.message) ?? "Odds feed unavailable" };
  }
  const rows = Array.isArray(payload?.data)
    ? payload.data
    : payload?.data && typeof payload.data === "object"
      ? Object.values(payload.data)
      : [];
  return { rows, status: response.status, error: null };
}

async function fetchSportmonksFixtures(token: string, date: string) {
  const endpoint = new URL(`https://api.sportmonks.com/v3/football/fixtures/date/${date}`);
  endpoint.searchParams.set("include", "participants;league;state;scores;events;periods");
  const response = await fetch(endpoint, {
    headers: { Authorization: token, Accept: "application/json" },
    signal: AbortSignal.timeout(20000),
  });
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error(text(payload?.message) ?? "Sportmonks request failed");
    (error as any).status = response.status;
    throw error;
  }
  const rows = Array.isArray(payload?.data)
    ? payload.data
    : payload?.data && typeof payload.data === "object"
      ? Object.values(payload.data)
      : [];
  return rows.slice(0, 500).map(mapSportmonksFixture).filter((f: any) =>
    f.external_id !== null && f.home_team_name && f.away_team_name && f.starts_at
  );
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "POST required" }, 405);

  const requestBody = await req.json().catch(() => ({}));
  const cronSecret = req.headers.get("x-yhbet-cron-secret");
  const isCron = Boolean(cronSecret);
  const refreshCatalogue = Boolean((requestBody as any)?.refresh_catalogue);
  const authorization = req.headers.get("Authorization") ?? "";
  const jwt = authorization.replace(/^Bearer\s+/i, "");
  if (!isCron && (!jwt || jwt === authorization)) return json({ error: "Sign in as the YarnHub Owner first." }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseKey = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  if (!supabaseUrl || !supabaseKey) return json({ error: "Supabase function environment is incomplete." }, 500);

  const supabase = createClient(supabaseUrl, supabaseKey, {
    global: authorization ? { headers: { Authorization: authorization } } : {},
    auth: { persistSession: false, autoRefreshToken: false },
  });

  if (isCron) {
    const { data: cronAuthorized, error: cronAuthError } = await supabase.rpc("yarnhub_provider_cron_authorized", {
      p_secret: cronSecret,
    });
    if (cronAuthError || cronAuthorized !== true) return json({ error: "Scheduled provider credential rejected." }, 401);
  } else {
    const { data: userData, error: authError } = await supabase.auth.getUser(jwt);
    if (authError || !userData?.user) return json({ error: "A valid signed-in session is required." }, 401);
    const { data: ownerStatus, error: ownerError } = await supabase.rpc("yarnhub_owner_football_status");
    if (ownerError || !ownerStatus) return json({ error: "Permanent Owner access required." }, 403);
  }

  const token = Deno.env.get("SPORTMONKS_API_TOKEN");
  if (!token) {
    await supabase.rpc("yarnhub_owner_football_provider_error", {
      p_provider_key: "sportmonks",
      p_status: "not_configured",
      p_message: "SPORTMONKS_API_TOKEN is not configured as a server-side secret.",
      p_http_status: null,
    });
    return json({
      error: "Sportmonks is not connected yet. Add SPORTMONKS_API_TOKEN as a Supabase Edge Function secret; never paste it into YarnHub or chat.",
      provider: "sportmonks",
      connected: false,
    }, 503);
  }

  let stage = "sportmonks_fetch";
  try {
    const lagosParts = new Intl.DateTimeFormat("en-CA", {
      timeZone: "Africa/Lagos", year: "numeric", month: "2-digit", day: "2-digit",
    }).formatToParts(new Date());
    const dateParts = Object.fromEntries(lagosParts.map((part) => [part.type, part.value]));
    const today = `${dateParts.year}-${dateParts.month}-${dateParts.day}`;
    let providerMarketCount = 0;
    let marketCatalogueWarning: string | null = null;
    let marketCatalogue: any[] = [];
    if (refreshCatalogue || !isCron) {
      try {
        marketCatalogue = await fetchSportmonksMarketCatalogue(token);
        if (!isCron) {
          const { data: catalogueData, error: catalogueError } = await supabase.rpc("yarnhub_owner_football_ingest_market_catalog", {
            p_catalogue: marketCatalogue,
          });
          if (catalogueError) throw catalogueError;
          providerMarketCount = Number(catalogueData?.markets_upserted ?? 0);
        }
      } catch (catalogueError) {
        marketCatalogueWarning = (catalogueError instanceof Error ? catalogueError.message : "Market catalogue unavailable").slice(0, 240);
      }
    }

    const scheduledRows: any[] = [];
    for (let dayOffset = 0; dayOffset < 5; dayOffset += 1) {
      const date = new Date(Date.now() + dayOffset * 86400000).toISOString().slice(0, 10);
      scheduledRows.push(...await fetchSportmonksFixtures(token, date));
    }
    const scheduled = scheduledRows;
    const liveRows = await fetchSportmonksCollection(token, "livescores/inplay", "participants;league;state;scores;events;periods");
    const byExternalId = new Map<number, any>();
    for (const item of scheduled) byExternalId.set(Number(item.external_id), item);
    for (const item of liveRows) {
      const mapped = mapSportmonksFixture(item);
      if (mapped.external_id !== null && mapped.home_team_name && mapped.away_team_name && mapped.starts_at) {
        const existing = byExternalId.get(mapped.external_id);
        byExternalId.set(mapped.external_id, existing ? { ...existing, ...mapped, raw_data: item } : mapped);
      }
    }
    const fixtures = Array.from(byExternalId.values()).slice(0, 500);
    stage = "database_import";
    let importedData: any = null;
    if (!isCron) {
      const { data, error } = await supabase.rpc("yarnhub_owner_import_football_fixtures", {
        p_provider_key: "sportmonks",
        p_fixtures: fixtures,
        p_http_status: 200,
      });
      if (error) throw error;
      importedData = data;
    }

    let eventRows = 0;
    const detailPayloads: any[] = [];
    let prematchQuotes = 0;
    let inplayQuotes = 0;
    let oddsRestricted = 0;
    let oddsChecked = 0;
    const detailCandidates = fixtures.filter((f: any) =>
      f.external_id !== null && (
        (Array.isArray(f.raw_data?.events) && f.raw_data.events.length > 0) ||
        f.is_live ||
        (f.starts_at && new Date(f.starts_at).getTime() > Date.now())
      )
    ).sort((a: any, b: any) => Number(Boolean(b.is_live)) - Number(Boolean(a.is_live))).slice(0, 10);

    for (const fixture of detailCandidates) {
      let preOdds: any[] = [];
      let liveOdds: any[] = [];
      oddsChecked += 1;
      const odds = await fetchSportmonksOdds(token, Number(fixture.external_id), Boolean(fixture.is_live));
      if (odds.status === 403 || odds.status === 401) oddsRestricted += 1;
      if (odds.status === 429) oddsRestricted += 1;
      if (fixture.is_live) liveOdds = odds.rows;
      else preOdds = odds.rows;
      const events = Array.isArray(fixture.raw_data?.events) ? fixture.raw_data.events : [];
      detailPayloads.push({
        external_fixture_id: Number(fixture.external_id),
        events,
        prematch_odds: preOdds,
        inplay_odds: liveOdds,
      });
      if (!isCron) {
        const { data: detailData, error: detailError } = await supabase.rpc("yarnhub_owner_football_ingest_provider_details", {
          p_external_fixture_id: Number(fixture.external_id),
          p_provider_key: "sportmonks",
          p_events: events,
          p_prematch_odds: preOdds,
          p_inplay_odds: liveOdds,
        });
        if (detailError) throw detailError;
        eventRows += Number(detailData?.events_upserted ?? 0);
        prematchQuotes += Number(detailData?.prematch_quotes_staged ?? 0);
        inplayQuotes += Number(detailData?.inplay_quotes_staged ?? 0);
      }
    }

    let cronRun: any = null;
    let autoMarketResult: any = null;
    if (isCron) {
      const { data: cronData, error: cronError } = await supabase.rpc("yarnhub_provider_cron_run", {
        p_secret: cronSecret,
        p_fixtures: fixtures,
        p_details: detailPayloads,
        p_catalogue: marketCatalogue,
      });
      if (cronError) throw cronError;
      cronRun = cronData;
      importedData = cronData?.import;
      autoMarketResult = cronData?.automatic_market_operations;
      providerMarketCount = Number(cronData?.catalogue?.markets_upserted ?? 0);
    } else {
      const { data: autoData, error: autoError } = await supabase.rpc("yarnhub_owner_football_auto_publish_provider_markets", {
        p_limit: 1000,
      });
      if (autoError) throw autoError;
      autoMarketResult = autoData;
    }

    return json({
      success: true,
      provider: "sportmonks",
      imported: Number(importedData?.imported ?? 0),
      live_fixtures_seen: liveRows.length,
      event_records_upserted: eventRows,
      prematch_quotes_staged: prematchQuotes,
      inplay_quotes_staged: inplayQuotes,
      automatic_market_operations: autoMarketResult,
      scheduled_run: isCron,
      cron_import_summary: cronRun,
      provider_markets_discovered: providerMarketCount,
      market_catalogue_warning: marketCatalogueWarning,
      odds_access: oddsRestricted > 0 ? "some odds endpoints were restricted or rate-limited; see subscription access" : "no restriction reported on checked odds requests",
      odds_requests_checked: oddsChecked,
      note: "Fixtures and fresh odds are imported automatically. Only complete, approved market mappings can publish; stale markets are suspended. Provider sync never debits or credits member wallets.",
    });
  } catch (error) {
    const status = Number((error as any)?.status ?? 0);
    const errorMessage = error instanceof Error
      ? error.message
      : text((error as any)?.message) ?? text((error as any)?.details) ?? text((error as any)?.hint) ?? "Unknown provider/import error";
    const safeMessage = errorMessage.slice(0, 500);
    const providerStatus = status === 429 ? "rate_limited" : "error";
    console.error("YarnHub football provider failure", { stage, status: status || null, message: safeMessage });
    const { error: logError } = await supabase.rpc("yarnhub_owner_football_provider_error", {
      p_provider_key: "sportmonks",
      p_status: providerStatus,
      p_message: `${stage}: ${safeMessage}`,
      p_http_status: status || null,
    });
    return json({
      error: safeMessage,
      stage,
      provider: "sportmonks",
      http_status: status || null,
      log_error: logError?.message ?? null,
    }, status === 429 ? 429 : 502);
  }
});
