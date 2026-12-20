# YHbet Phases 14D–15 implementation and QA

## Scheduled provider sync
- Supabase Edge Function `yarnhub-football-provider` is ACTIVE at version 16.
- JWT verification is disabled only because the function enforces a valid signed-in permanent Owner session for manual use, or a high-entropy Vault-backed scheduled secret for cron use.
- Public cron work is routed through one SECURITY DEFINER dispatcher; the secret is checked before any provider fetch or database write. Old public cron RPC wrappers were dropped.
- `yhbet-provider-sync` runs every 5 minutes and has a successful pg_cron run recorded at 10:35 UTC.
- `yhbet-provider-catalogue-refresh` runs daily at 03:15 UTC.
- The sync fetches the next five fixture dates, current livescores, and up to four rotating pre-match odds fixtures per run. Live odds are not requested because the current Sportmonks free plan does not include in-play odds.
- Provider fixture imports are automatically approved. Manual fixture-by-fixture approval is no longer part of routine operations.

## Actual provider data verified
- Latest successful sync returned HTTP 200 and imported/refreshed 10 fixtures.
- At the latest inventory check: 10 fixtures, all 10 automatically approved; 35,652 staged odds rows; 202 provider market catalogue entries.
- Sportmonks catalogue contains 12 markets with its winning-calculation flag. Only two exact market types are currently mapped and enabled:
  - Market ID 1, Fulltime Result → YHbet Match Winner (Home/Draw/Away).
  - Market ID 14, Both Teams To Score → YHbet Both Teams to Score (Yes/No).
- These two mappings are recorded as approved with reasons and mapping audit rows. Other YHbet market types remain disabled until provider calculation and settlement coverage are proven.
- The current feed has pre-match odds. No in-play quotes have been received; live wagering and live Cash Out remain unavailable on this plan.

## Market and odds safeguards
- Auto-publishing selects one complete bookmaker quote set per fixture/market to avoid duplicate bookmaker cards.
- Provider market identity is stable across bookmaker changes.
- Pre-match quote freshness is limited to five minutes; in-play freshness remains 30 seconds for receipt and 60 seconds for provider update.
- The 5% margin is applied once when offered odds are calculated.
- Incomplete, stopped, suspended, or stale quotes cannot be placed; automatic suspension runs after refresh.
- Real-feed market creation, selection completeness, no-duplicate-bookmaker, and 5% margin assertions passed in a rollback-only QA transaction.

## Member betting, settlement and Cash Out QA
- Member quote/place uses only the signed-in member's YC wallet; anon cannot execute member quote, place, or Cash Out functions.
- Direct anon/authenticated SELECT access to private member bet tables is denied.
- Transaction QA (rolled back): real provider market quote/place; duplicate idempotency replay without a second debit; real-feed Cash Out offer/accept; frozen wallet blocks a new stake.
- Settlement QA (rolled back): final-score win payout; accumulator with one void and one win; cancelled single refund; repeated settlement does not pay twice; ledger and notification outbox writes are part of the same transaction.
- Postponed fixtures remain pending. Cancelled/abandoned fixture legs are voided. Unsupported market types remain pending and cannot be newly published.
- Bet Builder Cash Out remains disabled; Singles and Accumulators can request a 20-second offer when every leg has fresh, open provider prices.

## Current launch gates
- `football_arena_private_test_only=false`; YHbet is no longer marked test-only. `football_arena_enabled=false`, so member wagering remains intentionally disabled.
- No provider market is currently open and there are zero member bets. The real-feed market publishing test was rolled back.
- In-play odds are not available on the current provider plan.
- Nigerian regulatory/licensing obligations have not yet been assessed. Do not enable real member wagering until this is checked.
- Cloudflare Pages has not been deployed or tested on a real phone in this phase.

## Security Advisor review
- Current Security Advisor: 47 RLS-enabled/no-policy INFO findings; 13 anon SECURITY DEFINER warnings; 181 authenticated SECURITY DEFINER warnings; 1 leaked-password-protection warning.
- Current Performance Advisor: 120 unindexed-FK INFO findings, 29 auth/RLS initplan warnings, 8 multiple-permissive-policy warnings, and 34 unused-index INFO findings.
- Private tables remain in the non-exposed `app_private` schema with direct grants revoked. The no-policy INFO findings on private tables are not direct-access grants.
- The single anon-executable YHbet cron dispatcher is intentional and requires the Vault-held high-entropy secret. The remaining advisor findings are existing project-wide items and have not all been remediated.
