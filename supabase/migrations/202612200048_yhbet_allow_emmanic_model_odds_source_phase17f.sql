-- Phase 17F: permit the Emmanic automatic odds engine to persist its own markets.
-- Existing manual-test and provider market sources remain valid.
alter table app_private.yarnhub_football_markets
 drop constraint if exists yarnhub_football_markets_odds_source_check;

alter table app_private.yarnhub_football_markets
 add constraint yarnhub_football_markets_odds_source_check
 check (odds_source = any (array['manual_test'::text,'provider'::text,'emmanic_model'::text]));
