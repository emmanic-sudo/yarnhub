create or replace function public.yarnhub_owner_football_import_provider_market(p_feed_ids bigint[],p_reason text)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare
 v_first app_private.yarnhub_football_provider_odds_feed%rowtype;
 v_fixture app_private.yarnhub_football_fixtures%rowtype;
 v_mapping app_private.yarnhub_football_provider_market_mappings%rowtype;
 v_catalogue app_private.yarnhub_football_provider_market_catalog%rowtype;
 v_market_enabled boolean;v_margin numeric;v_market_id uuid;v_item record;
 v_count integer;v_unique integer;v_key text;v_offered numeric;v_selection_count integer:=0;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_feed_ids is null or cardinality(p_feed_ids)<2 or cardinality(p_feed_ids)>100 then raise exception 'Select 2 to 100 provider odds rows from one market'; end if;
 if cardinality(p_feed_ids)<>(select count(distinct x) from unnest(p_feed_ids) x) then raise exception 'Duplicate odds rows selected'; end if;
 if length(btrim(coalesce(p_reason,'')))<3 then raise exception 'A reason is required'; end if;
 select * into v_first from app_private.yarnhub_football_provider_odds_feed where id=p_feed_ids[1];
 if not found then raise exception 'Provider odds row not found'; end if;
 if v_first.provider_key<>'sportmonks' or v_first.feed_type<>'pre_match' then raise exception 'Only Sportmonks pre-match odds can be imported in this phase'; end if;
 if v_first.is_suspended or v_first.is_stopped or v_first.received_at<now()-interval '30 seconds' or (v_first.provider_updated_at is not null and v_first.provider_updated_at<now()-interval '60 seconds') then raise exception 'Odds are suspended, stopped or stale; sync again'; end if;
 select * into v_fixture from app_private.yarnhub_football_fixtures where id=v_first.fixture_id for update;
 if not found or not v_fixture.is_approved or v_fixture.is_suspended or v_fixture.is_live or v_fixture.starts_at<=now() or v_fixture.match_status not in ('scheduled','not_started') then raise exception 'Fixture must be approved, unsuspended and not started'; end if;
 select * into v_catalogue from app_private.yarnhub_football_provider_market_catalog where provider_key=v_first.provider_key and external_market_id=v_first.external_market_id;
 if not found or v_catalogue.has_winning_calculations is distinct from true then raise exception 'Provider market does not confirm reliable winning calculations'; end if;
 select * into v_mapping from app_private.yarnhub_football_provider_market_mappings where provider_key=v_first.provider_key and external_market_id=v_first.external_market_id and mapping_status='approved';
 if not found then raise exception 'Owner-approved provider market mapping required'; end if;
 select enabled into v_market_enabled from app_private.yarnhub_football_market_catalog where market_code=v_mapping.yarnhub_market_code;
 if v_market_enabled is distinct from true then raise exception 'Enable this YarnHub market type before importing odds'; end if;
 select football_bookmaker_margin_percent into v_margin from app_private.yarnhub_economy_settings where id=1;
 if v_margin is null or v_margin<0 or v_margin>=50 then raise exception 'Invalid bookmaker margin setting'; end if;
 select count(*),count(distinct coalesce(m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g'),'')) into v_count,v_unique
 from app_private.yarnhub_football_provider_odds_feed o
 left join app_private.yarnhub_football_provider_market_mappings m on m.provider_key=o.provider_key and m.external_market_id=o.external_market_id
 where o.id=any(p_feed_ids) and o.fixture_id=v_first.fixture_id and o.provider_key=v_first.provider_key
 and o.external_market_id=v_first.external_market_id and o.feed_type=v_first.feed_type
 and o.bookmaker_id is not distinct from v_first.bookmaker_id
 and coalesce(o.total,'')=coalesce(v_first.total,'') and coalesce(o.handicap,'')=coalesce(v_first.handicap,'')
 and not o.is_suspended and not o.is_stopped and o.decimal_odds>1
 and o.received_at>=now()-interval '30 seconds'
 and (o.provider_updated_at is null or o.provider_updated_at>=now()-interval '60 seconds')
 and nullif(m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g'),'') is not null;
 if v_count<>cardinality(p_feed_ids) then raise exception 'Selected odds must share one fixture, market, bookmaker and line, with fresh active mapped selections'; end if;
 if v_unique<>v_count then raise exception 'Two provider selections map to the same YarnHub selection key'; end if;
 if exists(select 1 from unnest(p_feed_ids) x join app_private.yarnhub_football_provider_odds_feed o on o.id=x
 left join app_private.yarnhub_football_provider_market_mappings m on m.provider_key=o.provider_key and m.external_market_id=o.external_market_id
 where nullif(m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g'),'') is null) then raise exception 'Every selected provider selection needs an explicit approved alias'; end if;
 if exists(select 1 from app_private.yarnhub_football_markets where fixture_id=v_first.fixture_id and market_code=v_mapping.yarnhub_market_code and provider_market_id=(v_first.external_market_id::text||':'||coalesce(v_first.bookmaker_id::text,'unknown')||':'||coalesce(v_first.total,v_first.handicap,''))) then raise exception 'This provider market and line have already been imported'; end if;
 insert into app_private.yarnhub_football_markets(fixture_id,market_code,market_label,market_line,provider_market_id,status,provider_verified,odds_source,created_by,updated_by,admin_reason)
 values(v_first.fixture_id,v_mapping.yarnhub_market_code,v_catalogue.market_name,coalesce(v_first.total,v_first.handicap),v_first.external_market_id::text||':'||coalesce(v_first.bookmaker_id::text,'unknown')||':'||coalesce(v_first.total,v_first.handicap,''),'draft',true,'provider',auth.uid(),auth.uid(),btrim(p_reason))
 returning id into v_market_id;
 for v_item in
  select o.*,m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g') selection_key
  from app_private.yarnhub_football_provider_odds_feed o
  join app_private.yarnhub_football_provider_market_mappings m on m.provider_key=o.provider_key and m.external_market_id=o.external_market_id and m.mapping_status='approved'
  where o.id=any(p_feed_ids) order by o.selection_label
 loop
  v_key:=v_item.selection_key;
  v_offered:=round(1+(v_item.decimal_odds-1)*(1-v_margin/100),4);
  insert into app_private.yarnhub_football_market_selections(market_id,selection_key,selection_label,provider_selection_id,provider_decimal_odds,offered_decimal_odds)
  values(v_market_id,v_key,v_item.selection_label,coalesce(v_item.external_odds_id::text,v_item.id::text),v_item.decimal_odds,v_offered);
  v_selection_count:=v_selection_count+1;
 end loop;
 insert into app_private.yarnhub_football_test_bet_audit(action,reason,actor_id,after_state)
 values('provider_test_market_imported',btrim(p_reason),auth.uid(),jsonb_build_object('market_id',v_market_id,'fixture_id',v_first.fixture_id,'external_market_id',v_first.external_market_id,'bookmaker_id',v_first.bookmaker_id,'feed_ids',p_feed_ids,'selection_count',v_selection_count,'margin_percent',v_margin,'status','draft'));
 return jsonb_build_object('success',true,'market_id',v_market_id,'market_code',v_mapping.yarnhub_market_code,'selection_count',v_selection_count,'status','draft','margin_percent',v_margin);
end;$function$;
revoke all on function public.yarnhub_owner_football_import_provider_market(bigint[],text) from public,anon;
grant execute on function public.yarnhub_owner_football_import_provider_market(bigint[],text) to authenticated;