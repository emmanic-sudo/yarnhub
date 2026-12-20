# YHbet Phases 14D–15 verification notes

- Provider Edge Function deployed as version 12; JWT verification is disabled only because the function enforces either a valid signed-in permanent Owner session or the Vault-backed scheduled-sync secret before doing work.
- pg_cron job `yhbet-provider-sync` scheduled every 10 minutes.
- pg_cron job `yhbet-provider-catalogue-refresh` scheduled daily at 03:15 UTC.
- Vault holds the scheduled-sync secret and project URL; the secret is never stored in frontend source or returned by the public API.
- Provider sync fetches the next five fixture dates, in-play livescores, and up to ten odds-detail fixtures per run to stay within the Sportmonks free-tier request budget.
- Provider fixture importer marks incoming non-manual provider fixtures approved; provider markets still require enabled market catalog, approved provider market mapping, complete selection aliases, fresh odds, and settlement-supported market code.
- Supported automatic score settlement markets: Match Winner, Double Chance, Over/Under Goals, Both Teams to Score, Correct Score. Other market types remain blocked from automatic publication until a verified settlement method is added.
- Automatic member settlement writes YC wallet credits/refunds, immutable ledger entries, bet audit and in-app notification outbox records. Postponed fixtures remain pending; cancelled/abandoned fixtures void affected legs; accumulators continue with void legs at odds 1.00.
- Member Cash Out is available only for open singles/accumulators with complete current provider-backed open markets; Bet Builder Cash Out remains disabled. Offers expire after 20 seconds; accept is one-time and ledger-backed.
- Transaction QA (all rolled back): single member quote/place; duplicate idempotency replay without a second debit; frozen wallet blocks a new stake; automatic finished-result win payout; accumulator void+win payout; cancelled single refund; duplicate settlement does not pay twice; Cash Out offer calculation and acceptance; duplicate Cash Out rejected; cron wrapper accepts valid Vault secret; provider fixture import auto-approves.
- Real Sportmonks odds are still not confirmed in the feed. Latest live counts before the next scheduled sync: 9 fixtures, 0 approved, 0 odds quotes, 0 member bets. Public wagering remains disabled.
- No Cloudflare Pages deployment or live browser/device testing was performed.
- Existing Supabase Security Advisor warnings require separate remediation review; this phase does not claim the project has zero advisories.
