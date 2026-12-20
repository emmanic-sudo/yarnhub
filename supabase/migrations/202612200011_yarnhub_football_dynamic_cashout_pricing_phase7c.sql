begin;
create table if not exists app_private.yarnhub_football_live_odds_snapshots(
 id bigint generated always as identity primary key,
 fixture_id uuid not null references app_private.yarnhub_football_fixtures(id) on delete cascade,
 market_id uuid not null references app_private.yarnhub_football_markets(id) on delete cascade,
 selection_id uuid not null references app_private.yarnhub_football_market_selections(id) on delete cascade,
 provider_key text not null,
 decimal_odds numeric(12,4) not null check(decimal_odds>1 and decimal_odds<=10000),
 provider_observed_at timestamptz not null,
 received_at timestamptz not null default now(),
 provider_event_id text,
 source_payload jsonb not null default '{}'::jsonb
);
create index if not exists yarnhub_live_odds_latest_idx
 on app_private.yarnhub_football_live_odds_snapshots(selection_id,provider_observed_at desc,received_at desc);
alter table app_private.yarnhub_football_live_odds_snapshots enable row level security;
revoke all on app_private.yarnhub_football_live_odds_snapshots from public,anon,authenticated;

create or replace function public.yarnhub_owner_football_test_cashout_ingest_odds(
 p_fixture_id uuid,p_provider_key text,p_observed_at timestamptz,p_quotes jsonb,p_provider_event_id text default null
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare f app_private.yarnhub_football_fixtures%rowtype; v_count integer:=0; v_item jsonb; v_selection uuid; v_market uuid; v_odds numeric; v_market_source text; v_provider_selection text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_fixture_id is null or length(trim(coalesce(p_provider_key,'')))<2 or p_observed_at is null or jsonb_typeof(p_quotes)<>'array' or jsonb_array_length(p_quotes)=0 or jsonb_array_length(p_quotes)>100 then raise exception 'Valid fixture, provider, timestamp and odds quotes are required'; end if;
 if p_observed_at<now()-interval '30 seconds' or p_observed_at>now()+interval '5 seconds' then raise exception 'Provider odds timestamp is stale or in the future'; end if;
 select * into f from app_private.yarnhub_football_fixtures where id=p_fixture_id for share;
 if not found or not f.is_approved or f.is_suspended or not f.provider_has_odds or f.provider_key<>trim(p_provider_key) then raise exception 'Fixture is not eligible for provider odds'; end if;
 if not (f.is_live or f.starts_at>now()) then raise exception 'Odds can only be ingested before kickoff or during live play'; end if;
 for v_item in select value from jsonb_array_elements(p_quotes) loop
  begin v_selection:=(v_item->>'selection_id')::uuid; v_odds:=(v_item->>'decimal_odds')::numeric;
  exception when others then raise exception 'Each quote requires a valid selection_id and decimal_odds'; end;
  select s.market_id,s.provider_selection_id,m.odds_source into v_market,v_provider_selection,v_market_source
  from app_private.yarnhub_football_market_selections s join app_private.yarnhub_football_markets m on m.id=s.market_id
  where s.id=v_selection and m.fixture_id=p_fixture_id and s.is_active and m.status='open'
   and m.provider_verified and m.provider_market_id is not null;
  if not found or v_market_source is distinct from trim(p_provider_key) or v_provider_selection is null then raise exception 'Selection is not mapped to a verified provider market'; end if;
  if v_odds<=1 or v_odds>10000 then raise exception 'Provider decimal odds are outside the allowed range'; end if;
  insert into app_private.yarnhub_football_live_odds_snapshots(fixture_id,market_id,selection_id,provider_key,decimal_odds,provider_observed_at,provider_event_id,source_payload)
  values(p_fixture_id,v_market,v_selection,trim(p_provider_key),v_odds,p_observed_at,nullif(trim(coalesce(p_provider_event_id,'')),''),v_item);
  v_count:=v_count+1;
 end loop;
 return jsonb_build_object('success',true,'stored_quotes',v_count,'provider_observed_at',p_observed_at);
end;$function$;

create or replace function public.yarnhub_owner_football_test_cashout_calculate(p_bet_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare b app_private.yarnhub_football_test_bets%rowtype; v_count integer; v_fresh integer; v_current_odds numeric; v_offer bigint; v_bad integer;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select * into b from app_private.yarnhub_football_test_bets where id=p_bet_id;
 if not found or b.status<>'open' then return jsonb_build_object('available',false,'reason','Bet is not open'); end if;
 if b.bet_type='bet_builder' then return jsonb_build_object('available',false,'reason','Bet Builder Cash Out is disabled until correlated-market pricing is supported'); end if;
 select count(*),count(*) filter(where l.settlement_result<>'pending'),
 count(*) filter(where not f.is_approved or f.is_suspended or f.result_status<>'awaiting'
   or not f.provider_has_odds or not (f.is_live or f.starts_at>now())
   or m.status<>'open' or not m.provider_verified or m.odds_source is distinct from f.provider_key)
 into v_count,v_bad,v_fresh
 from app_private.yarnhub_football_test_bet_legs l
 join app_private.yarnhub_football_fixtures f on f.id=l.fixture_id
 join app_private.yarnhub_football_markets m on m.id=l.market_id
 where l.bet_id=p_bet_id;
 if v_count=0 or v_bad>0 then return jsonb_build_object('available',false,'reason','One or more selections are not eligible for Cash Out'); end if;
 with latest as (
  select distinct on(s.selection_id) s.selection_id,s.decimal_odds,s.provider_observed_at
  from app_private.yarnhub_football_live_odds_snapshots s
  join app_private.yarnhub_football_test_bet_legs l on l.selection_id=s.selection_id and l.bet_id=p_bet_id
  order by s.selection_id,s.provider_observed_at desc,s.received_at desc
 ), joined as (
  select l.id,latest.decimal_odds,latest.provider_observed_at
  from app_private.yarnhub_football_test_bet_legs l left join latest on latest.selection_id=l.selection_id
  where l.bet_id=p_bet_id
 )
 select count(*) filter(where decimal_odds is not null and provider_observed_at>=now()-interval '30 seconds' and provider_observed_at<=now()+interval '5 seconds'),
 count(*) filter(where decimal_odds is null or provider_observed_at<now()-interval '30 seconds' or provider_observed_at>now()+interval '5 seconds'),
 exp(sum(ln(decimal_odds))) filter(where decimal_odds is not null and provider_observed_at>=now()-interval '30 seconds' and provider_observed_at<=now()+interval '5 seconds')
 into v_fresh,v_bad,v_current_odds from joined;
 if v_bad>0 or v_fresh<>v_count or v_current_odds is null or v_current_odds<=0 then return jsonb_build_object('available',false,'reason','Fresh provider odds are missing for one or more selections'); end if;
 v_offer:=least(b.potential_return_yc::bigint,greatest(0,floor((b.stake_yc*b.total_odds)/v_current_odds)::bigint));
 if v_offer<1 then return jsonb_build_object('available',false,'reason','Calculated Cash Out amount is below 1 YC'); end if;
 return jsonb_build_object('available',true,'bet_id',p_bet_id,'offer_yc',v_offer,'current_total_odds',round(v_current_odds,6),
  'accepted_total_odds',b.total_odds,'stake_yc',b.stake_yc,'expires_in_seconds',20,'pricing_source','fresh_provider_odds');
end;$function$;

create or replace function public.yarnhub_owner_football_test_cashout_refresh_offer(p_bet_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare q jsonb; r jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 q:=public.yarnhub_owner_football_test_cashout_calculate(p_bet_id);
 if not coalesce((q->>'available')::boolean,false) then
  update app_private.yarnhub_football_test_bets set cashout_offer_yc=null,cashout_offer_expires_at=null,cashout_updated_at=now()
   where id=p_bet_id and status='open';
  return q;
 end if;
 r:=public.yarnhub_owner_football_test_cashout_offer(p_bet_id,(q->>'offer_yc')::bigint,20,'Dynamic offer from fresh provider odds');
 return q||jsonb_build_object('expires_at',r->'expires_at');
end;$function$;

revoke all on function public.yarnhub_owner_football_test_cashout_ingest_odds(uuid,text,timestamptz,jsonb,text) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_test_cashout_calculate(uuid) from public,anon,authenticated;
revoke all on function public.yarnhub_owner_football_test_cashout_refresh_offer(uuid) from public,anon,authenticated;
grant execute on function public.yarnhub_owner_football_test_cashout_ingest_odds(uuid,text,timestamptz,jsonb,text) to authenticated;
grant execute on function public.yarnhub_owner_football_test_cashout_calculate(uuid) to authenticated;
grant execute on function public.yarnhub_owner_football_test_cashout_refresh_offer(uuid) to authenticated;
commit;