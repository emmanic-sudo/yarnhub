create or replace function public.yarnhub_owner_football_refresh_provider_market(p_market_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare
 v_market app_private.yarnhub_football_markets%rowtype; v_fixture app_private.yarnhub_football_fixtures%rowtype;
 v_margin numeric; v_updated integer:=0; v_missing integer:=0; v_feed app_private.yarnhub_football_provider_odds_feed%rowtype;
 v_selection record; v_external_market bigint; v_bookmaker text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if length(btrim(coalesce(p_reason,'')))<3 then raise exception 'A reason is required'; end if;
 select * into v_market from app_private.yarnhub_football_markets where id=p_market_id for update;
 if not found or v_market.odds_source<>'provider' or not v_market.provider_verified or v_market.provider_market_id is null then raise exception 'Provider-verified market not found'; end if;
 select * into v_fixture from app_private.yarnhub_football_fixtures where id=v_market.fixture_id for share;
 if not found or not v_fixture.is_approved or v_fixture.is_suspended or v_fixture.is_live or v_fixture.starts_at<=now() or v_fixture.match_status not in ('scheduled','not_started') then raise exception 'Pre-match refresh requires an approved, unsuspended fixture that has not started'; end if;
 select football_bookmaker_margin_percent into v_margin from app_private.yarnhub_economy_settings where id=1;
 if v_margin is null or v_margin<0 or v_margin>=50 then raise exception 'Invalid bookmaker margin setting'; end if;
 v_external_market:=split_part(v_market.provider_market_id,':',1)::bigint; v_bookmaker:=split_part(v_market.provider_market_id,':',2);
 update app_private.yarnhub_football_markets set status='suspended',updated_by=auth.uid(),updated_at=now(),admin_reason=btrim(p_reason) where id=p_market_id;
 for v_selection in select * from app_private.yarnhub_football_market_selections where market_id=p_market_id and is_active for update loop
  select o.* into v_feed from app_private.yarnhub_football_provider_odds_feed o
  join app_private.yarnhub_football_provider_market_mappings mp on mp.provider_key=o.provider_key and mp.external_market_id=o.external_market_id and mp.mapping_status='approved'
  where o.fixture_id=v_market.fixture_id and o.provider_key='sportmonks' and o.feed_type='pre_match'
   and o.external_market_id=v_external_market and coalesce(o.bookmaker_id::text,'unknown')=v_bookmaker
   and coalesce(o.total,o.handicap,'')=coalesce(v_market.market_line,'')
   and mp.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g')=v_selection.selection_key
   and not o.is_suspended and not o.is_stopped and o.decimal_odds>1 and o.decimal_odds<=10000
   and o.received_at>=now()-interval '30 seconds' and (o.provider_updated_at is null or o.provider_updated_at>=now()-interval '60 seconds')
  order by o.received_at desc limit 1;
  if not found then update app_private.yarnhub_football_market_selections set is_active=false,updated_at=now() where id=v_selection.id; v_missing:=v_missing+1;
  else
   update app_private.yarnhub_football_market_selections set provider_selection_id=coalesce(v_feed.external_odds_id::text,v_feed.id::text),
    provider_decimal_odds=v_feed.decimal_odds,offered_decimal_odds=round(1+(v_feed.decimal_odds-1)*(1-v_margin/100),4),updated_at=now() where id=v_selection.id;
   v_updated:=v_updated+1;
  end if;
 end loop;
 insert into app_private.yarnhub_football_test_bet_audit(action,reason,actor_id,after_state)
 values('provider_market_odds_refreshed',btrim(p_reason),auth.uid(),jsonb_build_object('market_id',p_market_id,'updated_selections',v_updated,'missing_selections',v_missing,'status','suspended','margin_percent',v_margin));
 return jsonb_build_object('success',true,'market_id',p_market_id,'updated_selections',v_updated,'missing_selections',v_missing,'status','suspended','requires_owner_reopen',true,
 'message',case when v_missing>0 then 'Some outcomes were missing or stale and have been disabled. Review before reopening.' else 'All active outcomes refreshed. Review and manually reopen.' end);
end;
$$;

create or replace function public.yarnhub_owner_football_test_cashout_ingest_staged_odds(p_market_id uuid,p_reason text)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare
 v_market app_private.yarnhub_football_markets%rowtype; v_fixture app_private.yarnhub_football_fixtures%rowtype;
 v_selection record; v_feed app_private.yarnhub_football_provider_odds_feed%rowtype;
 v_external_market bigint; v_bookmaker text; v_updated integer:=0; v_missing integer:=0; v_feed_type text; v_observed timestamptz;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if length(btrim(coalesce(p_reason,'')))<3 then raise exception 'A reason is required'; end if;
 select * into v_market from app_private.yarnhub_football_markets where id=p_market_id for share;
 if not found or v_market.odds_source<>'provider' or not v_market.provider_verified or v_market.status<>'open' then return jsonb_build_object('available',false,'reason','An open provider-verified market is required'); end if;
 select * into v_fixture from app_private.yarnhub_football_fixtures where id=v_market.fixture_id for share;
 if not found or not v_fixture.is_approved or v_fixture.is_suspended or v_fixture.result_status<>'awaiting' or not (v_fixture.is_live or v_fixture.starts_at>now()) then return jsonb_build_object('available',false,'reason','Fixture is not eligible for Cash Out pricing'); end if;
 v_feed_type:=case when v_fixture.is_live then 'inplay' else 'pre_match' end;
 v_external_market:=split_part(v_market.provider_market_id,':',1)::bigint; v_bookmaker:=split_part(v_market.provider_market_id,':',2);
 for v_selection in select * from app_private.yarnhub_football_market_selections where market_id=p_market_id and is_active loop
  select o.* into v_feed from app_private.yarnhub_football_provider_odds_feed o
  join app_private.yarnhub_football_provider_market_mappings mp on mp.provider_key=o.provider_key and mp.external_market_id=o.external_market_id and mp.mapping_status='approved'
  where o.fixture_id=v_market.fixture_id and o.provider_key='sportmonks' and o.feed_type=v_feed_type
   and o.external_market_id=v_external_market and coalesce(o.bookmaker_id::text,'unknown')=v_bookmaker
   and coalesce(o.total,o.handicap,'')=coalesce(v_market.market_line,'')
   and mp.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g')=v_selection.selection_key
   and not o.is_suspended and not o.is_stopped and o.decimal_odds>1 and o.decimal_odds<=10000
   and o.received_at>=now()-interval '30 seconds' and (o.provider_updated_at is null or o.provider_updated_at>=now()-interval '60 seconds')
  order by o.received_at desc limit 1;
  if not found then v_missing:=v_missing+1;
  else
   v_observed:=coalesce(v_feed.provider_updated_at,v_feed.received_at);
   insert into app_private.yarnhub_football_live_odds_snapshots(fixture_id,market_id,selection_id,provider_key,decimal_odds,provider_observed_at,provider_event_id,source_payload)
   values(v_market.fixture_id,p_market_id,v_selection.id,'sportmonks',v_feed.decimal_odds,v_observed,v_feed.external_odds_id::text,v_feed.raw_data);
   v_updated:=v_updated+1;
  end if;
 end loop;
 if v_missing>0 or v_updated=0 then raise exception 'Fresh provider odds are missing for one or more active selections; Cash Out snapshots were not accepted'; end if;
 insert into app_private.yarnhub_football_test_bet_audit(action,reason,actor_id,after_state)
 values('provider_cashout_odds_ingested',btrim(p_reason),auth.uid(),jsonb_build_object('market_id',p_market_id,'fixture_id',v_market.fixture_id,'feed_type',v_feed_type,'quotes',v_updated));
 return jsonb_build_object('success',true,'available',true,'quotes_ingested',v_updated,'feed_type',v_feed_type);
end;
$$;

revoke all on function public.yarnhub_owner_football_refresh_provider_market(uuid,text) from public,anon;
grant execute on function public.yarnhub_owner_football_refresh_provider_market(uuid,text) to authenticated;
revoke all on function public.yarnhub_owner_football_test_cashout_ingest_staged_odds(uuid,text) from public,anon;
grant execute on function public.yarnhub_owner_football_test_cashout_ingest_staged_odds(uuid,text) to authenticated;
