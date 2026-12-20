create or replace function public.yarnhub_owner_football_test_bet_quote(p_wallet_id uuid,p_bet_type text,p_stake_yc bigint,p_selection_ids uuid[])
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare
 v_settings app_private.yarnhub_economy_settings%rowtype;
 v_wallet app_private.yarnhub_football_test_wallets%rowtype;
 v_count integer;v_total numeric:=1;v_return numeric;v_fixture_count integer;v_market_count integer;
 v_selections jsonb;v_invalid integer;v_conflict text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_bet_type not in ('single','accumulator','bet_builder') then raise exception 'Unsupported bet type'; end if;
 if p_stake_yc is null then raise exception 'Enter a stake'; end if;
 select * into v_settings from app_private.yarnhub_economy_settings where id=1;
 if p_stake_yc<v_settings.football_min_stake_yc or p_stake_yc>v_settings.football_max_stake_yc then raise exception 'Stake must be between % and % YC',v_settings.football_min_stake_yc,v_settings.football_max_stake_yc; end if;
 if p_selection_ids is null or cardinality(p_selection_ids)=0 then raise exception 'Add at least one selection'; end if;
 v_count:=cardinality(p_selection_ids);
 if v_count>v_settings.football_max_accumulator_selections then raise exception 'Maximum selections is %',v_settings.football_max_accumulator_selections; end if;
 if (select count(distinct x) from unnest(p_selection_ids) x)<>v_count then raise exception 'Duplicate selections are not allowed'; end if;
 if p_bet_type='single' and v_count<>1 then raise exception 'A single bet must contain exactly one selection'; end if;
 if p_bet_type in ('accumulator','bet_builder') and v_count<2 then raise exception 'This bet type needs at least two selections'; end if;
 select count(*) into v_invalid from unnest(p_selection_ids) x
 left join app_private.yarnhub_football_market_selections s on s.id=x
 left join app_private.yarnhub_football_markets m on m.id=s.market_id
 left join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id
 where s.id is null or not s.is_active or s.offered_decimal_odds is null or s.offered_decimal_odds<=1
  or m.status<>'open' or not f.is_approved or f.is_suspended
  or f.match_status not in ('scheduled','not_started') or f.starts_at<=now()
  or (m.odds_source='provider' and not exists(
    select 1 from app_private.yarnhub_football_provider_odds_feed o
    where o.fixture_id=m.fixture_id
      and o.external_market_id=split_part(m.provider_market_id,':',1)::bigint
      and (o.external_odds_id::text=s.provider_selection_id or o.id::text=s.provider_selection_id)
      and o.decimal_odds=s.provider_decimal_odds
      and not o.is_suspended and not o.is_stopped
      and o.received_at>=now()-interval '30 seconds'
      and (o.provider_updated_at is null or o.provider_updated_at>=now()-interval '60 seconds')
  ));
 if v_invalid>0 then raise exception 'One or more selections are unavailable, suspended, started or have no valid fresh provider odds'; end if;
 select count(distinct m.fixture_id),count(distinct m.id),coalesce(exp(sum(ln(s.offered_decimal_odds))),1),
  jsonb_agg(jsonb_build_object('selection_id',s.id,'selection',s.selection_label,'market',m.market_label,'fixture',f.home_team_name||' vs '||f.away_team_name,'fixture_id',f.id,'market_id',m.id,'odds',s.offered_decimal_odds) order by f.starts_at,m.market_label,s.selection_label)
 into v_fixture_count,v_market_count,v_total,v_selections
 from unnest(p_selection_ids) x join app_private.yarnhub_football_market_selections s on s.id=x
 join app_private.yarnhub_football_markets m on m.id=s.market_id join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id;
 if p_bet_type='bet_builder' then
  if v_fixture_count<>1 or v_market_count<>v_count then raise exception 'Bet Builder selections must be from one match and different markets'; end if;
  v_conflict:=app_private.yarnhub_football_builder_conflict(p_selection_ids);
  if v_conflict is not null then raise exception '%',v_conflict; end if;
 end if;
 if p_bet_type='accumulator' and v_fixture_count<>v_count then raise exception 'Accumulator must use one selection per match; use Bet Builder for same-match combinations'; end if;
 v_total:=round(v_total,6);v_return:=round(p_stake_yc*v_total,0);
 if v_return>v_settings.football_max_payout_yc then raise exception 'Potential return exceeds the % YC limit',v_settings.football_max_payout_yc; end if;
 select * into v_wallet from app_private.yarnhub_football_test_wallets where id=p_wallet_id and is_active;
 if not found then raise exception 'Active test wallet not found'; end if;
 return jsonb_build_object('valid',true,'bet_type',p_bet_type,'stake_yc',p_stake_yc,'total_odds',v_total,'potential_return_yc',v_return,'potential_profit_yc',v_return-p_stake_yc,'wallet_balance_yc',v_wallet.balance_yc,'sufficient_balance',v_wallet.balance_yc>=p_stake_yc,'selection_count',v_count,'selections',coalesce(v_selections,'[]'::jsonb),'margin_percent',v_settings.football_bookmaker_margin_percent);
end;$function$;
revoke all on function public.yarnhub_owner_football_test_bet_quote(uuid,text,bigint,uuid[]) from public,anon;
grant execute on function public.yarnhub_owner_football_test_bet_quote(uuid,text,bigint,uuid[]) to authenticated;