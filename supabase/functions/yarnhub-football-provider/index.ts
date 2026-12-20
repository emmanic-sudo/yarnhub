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
    provider_state_name: stateName,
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


async function fetchSportmonksHistoricalFixtures(token: string, startDate: string, endDate: string) {
  const rows: any[] = [];
  for (let page = 1; page <= 5; page += 1) {
    const endpoint = new URL(`https://api.sportmonks.com/v3/football/fixtures/between/${startDate}/${endDate}`);
    endpoint.searchParams.set("include", "participants;league;state;scores");
    endpoint.searchParams.set("per_page", "100");
    endpoint.searchParams.set("page", String(page));
    const response = await fetch(endpoint, {
      headers: { Authorization: token, Accept: "application/json" },
      signal: AbortSignal.timeout(25000),
    });
    const payload = await response.json().catch(() => ({}));
    if (!response.ok) {
      const error = new Error(text(payload?.message) ?? "Sportmonks historical fixtures request failed");
      (error as any).status = response.status;
      throw error;
    }
    if (Array.isArray(payload?.data)) rows.push(...payload.data);
    const hasMore = Boolean(payload?.pagination?.has_more ?? payload?.meta?.pagination?.has_more);
    if (!hasMore || !Array.isArray(payload?.data) || payload.data.length === 0) break;
    if (page === 5 || rows.length >= 500) {
      throw new Error("Historical date window exceeds the safe 500-fixture import limit; refusing to advance and skip results.");
    }
  }
  return rows.slice(0, 500).map(mapSportmonksFixture).filter((fixture: any) =>
    fixture.external_id !== null && fixture.match_status === "finished" &&
    fixture.home_score !== null && fixture.away_score !== null &&
    fixture.home_team_name && fixture.away_team_name && fixture.starts_at
  );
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
  // Scheduled jobs call server-only cron RPCs. Use the server-side service key
  // for cron requests; owner-triggered requests continue using the public key.
  const supabaseKey = isCron
    ? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY")
    : Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  if (!supabaseUrl || !supabaseKey) return json({ error: "Supabase function environment is incomplete for this request." }, 500);

  const supabase = createClient(supabaseUrl, supabaseKey, {
    global: authorization ? { headers: { Authorization: authorization } } : {},
    auth: { persistSession: false, autoRefreshToken: false },
  });

  if (isCron) {
    const { data: cronAuthData, error: cronAuthError } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
      p_secret: cronSecret, p_action: "authorize", p_payload: {},
    });
    if (cronAuthError || cronAuthData?.authorized !== true) return json({ error: "Scheduled provider credential rejected." }, 401);
  } else {
    const { data: userData, error: authError } = await supabase.auth.getUser(jwt);
    if (authError || !userData?.user) return json({ error: "A valid signed-in session is required." }, 401);
    const { data: ownerStatus, error: ownerError } = await supabase.rpc("yarnhub_owner_football_status");
    if (ownerError || !ownerStatus) return json({ error: "Permanent Owner access required." }, 403);
  }

  const token = Deno.env.get("SPORTMONKS_API_TOKEN");
  if (!token) {
    if (isCron) {
      await supabase.rpc("yarnhub_provider_cron_dispatch", {
        p_secret: cronSecret, p_action: "error",
        p_payload: { status: "not_configured", message: "SPORTMONKS_API_TOKEN is not configured as a server-side secret.", http_status: null },
      });
    } else {
      await supabase.rpc("yarnhub_owner_football_provider_error", {
        p_provider_key: "sportmonks",
        p_status: "not_configured",
        p_message: "SPORTMONKS_API_TOKEN is not configured as a server-side secret.",
        p_http_status: null,
      });
    }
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

    const scheduledBatches = await Promise.all(
      Array.from({ length: 5 }, (_, dayOffset) => {
        const date = new Date(Date.now() + dayOffset * 86400000).toISOString().slice(0, 10);
        return fetchSportmonksFixtures(token, date).catch(() => []);
      }),
    );
    const scheduled = scheduledBatches.flat();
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

    let historicalBackfill: any = { available: false, reason: "manual_or_non_cron_run" };
    if (isCron) {
      try {
        const { data: historyStatus, error: historyStatusError } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
          p_secret: cronSecret, p_action: "history_status", p_payload: {},
        });
        if (historyStatusError) throw historyStatusError;
        if (historyStatus?.available) {
          const historyRows = await fetchSportmonksHistoricalFixtures(token, historyStatus.start_date, historyStatus.end_date);
          const { data: historyImport, error: historyImportError } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
            p_secret: cronSecret, p_action: "historical_results", p_payload: { fixtures: historyRows },
          });
          if (historyImportError) throw historyImportError;
          const imported = Number(historyImport?.imported_confirmed_results ?? 0);
          const { data: historyAdvance, error: historyAdvanceError } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
            p_secret: cronSecret, p_action: "history_complete", p_payload: { imported },
          });
          if (historyAdvanceError) throw historyAdvanceError;
          historicalBackfill = { ...historyStatus, ...historyImport, advance: historyAdvance };
        } else {
          historicalBackfill = historyStatus ?? historicalBackfill;
        }
      } catch (historyError) {
        const message = (historyError instanceof Error ? historyError.message : "Historical backfill failed").slice(0, 350);
        await supabase.rpc("yarnhub_provider_cron_dispatch", {
          p_secret: cronSecret, p_action: "history_error", p_payload: { message },
        });
        historicalBackfill = { available: false, error: message };
      }
    }

    stage = "database_import";
    let importedData: any = null;
    if (isCron) {
      if (marketCatalogue.length > 0) {
        const { data: catalogueData, error: catalogueError } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
          p_secret: cronSecret, p_action: "catalogue", p_payload: { catalogue: marketCatalogue },
        });
        if (catalogueError) throw catalogueError;
        providerMarketCount = Number(catalogueData?.markets_upserted ?? 0);
      }
      const { data, error } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
        p_secret: cronSecret, p_action: "fixtures", p_payload: { fixtures },
      });
      if (error) throw error;
      importedData = data;
    } else {
      const { data, error } = await supabase.rpc("yarnhub_owner_import_football_fixtures", {
        p_provider_key: "sportmonks",
        p_fixtures: fixtures,
        p_http_status: 200,
      });
      if (error) throw error;
      importedData = data;
    }

    let eventRows = 0;
    let prematchQuotes = 0;
    let inplayQuotes = 0;
    let oddsRestricted = 0;
    let oddsChecked = 0;
    const liveEventCandidates = fixtures.filter((f: any) =>
      f.external_id !== null && (f.is_live || (Array.isArray(f.raw_data?.events) && f.raw_data.events.length > 0))
    ).slice(0, 6);
    const upcomingOddsCandidates = fixtures.filter((f: any) =>
      f.external_id !== null && !f.is_live && f.starts_at && new Date(f.starts_at).getTime() > Date.now()
    ).sort((a: any, b: any) => new Date(a.starts_at).getTime() - new Date(b.starts_at).getTime());
    const rotation = upcomingOddsCandidates.length
      ? Math.floor(Date.now() / 600000) % upcomingOddsCandidates.length
      : 0;
    const rotatedUpcoming = [...upcomingOddsCandidates.slice(rotation), ...upcomingOddsCandidates.slice(0, rotation)];
    const oddsCandidateIds = new Set(rotatedUpcoming.slice(0, 4).map((f: any) => Number(f.external_id)));
    const detailMap = new Map<number, any>();
    for (const fixture of liveEventCandidates) detailMap.set(Number(fixture.external_id), fixture);
    for (const fixture of rotatedUpcoming.slice(0, 4)) detailMap.set(Number(fixture.external_id), fixture);
    const detailCandidates = Array.from(detailMap.values()).slice(0, 10);

    const detailPayloads = await Promise.all(detailCandidates.map(async (fixture: any) => {
      let preOdds: any[] = [];
      const liveOdds: any[] = [];
      if (oddsCandidateIds.has(Number(fixture.external_id))) {
        oddsChecked += 1;
        const odds = await fetchSportmonksOdds(token, Number(fixture.external_id), false);
        if (odds.status === 403 || odds.status === 401 || odds.status === 429) oddsRestricted += 1;
        preOdds = odds.rows.slice(0, 1500);
        prematchQuotes += preOdds.length;
      }
      const events = Array.isArray(fixture.raw_data?.events) ? fixture.raw_data.events.slice(0, 500) : [];
      return { external_fixture_id: Number(fixture.external_id), events, prematch_odds: preOdds, inplay_odds: liveOdds };
    }));

    for (const detail of detailPayloads) {
      if (isCron) {
        const { data: detailData, error: detailError } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
          p_secret: cronSecret, p_action: "detail", p_payload: detail,
        });
        if (detailError) throw detailError;
        eventRows += Number(detailData?.events_upserted ?? 0);
        inplayQuotes += Number(detailData?.inplay_quotes_staged ?? 0);
      } else {
        const { data: detailData, error: detailError } = await supabase.rpc("yarnhub_owner_football_ingest_provider_details", {
          p_external_fixture_id: detail.external_fixture_id,
          p_provider_key: "sportmonks",
          p_events: detail.events,
          p_prematch_odds: detail.prematch_odds,
          p_inplay_odds: detail.inplay_odds,
        });
        if (detailError) throw detailError;
        eventRows += Number(detailData?.events_upserted ?? 0);
        inplayQuotes += Number(detailData?.inplay_quotes_staged ?? 0);
      }
    }

    let autoMarketResult: any = null;
    let cronRun: any = null;
    if (isCron) {
      const { data: finalData, error: finalError } = await supabase.rpc("yarnhub_provider_cron_dispatch", {
        p_secret: cronSecret, p_action: "finalize", p_payload: {},
      });
      if (finalError) throw finalError;
      cronRun = finalData;
      autoMarketResult = finalData?.automatic_market_operations;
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
      historical_backfill: historicalBackfill,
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
    const { error: logError } = isCron
      ? await supabase.rpc("yarnhub_provider_cron_dispatch", {
          p_secret: cronSecret, p_action: "error",
          p_payload: { status: providerStatus, message: `${stage}: ${safeMessage}`, http_status: status || null },
        })
      : await supabase.rpc("yarnhub_owner_football_provider_error", {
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
