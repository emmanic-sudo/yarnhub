create or replace function app_private.yarnhub_football_builder_conflict(p_selection_ids uuid[])
returns text language plpgsql stable security definer set search_path=''
as $function$
declare a record;b record;na text;nb text;oa text;ob text;sa integer;sb integer;la numeric;lb numeric;ha text;hb text;
begin
 for a in select s.id selection_id,s.selection_key,s.selection_label,m.market_code,m.market_line,m.fixture_id
  from unnest(p_selection_ids) x join app_private.yarnhub_football_market_selections s on s.id=x
  join app_private.yarnhub_football_markets m on m.id=s.market_id
 loop
  for b in select s.id selection_id,s.selection_key,s.selection_label,m.market_code,m.market_line,m.fixture_id
   from unnest(p_selection_ids) x join app_private.yarnhub_football_market_selections s on s.id=x
   join app_private.yarnhub_football_markets m on m.id=s.market_id
   where s.id>a.selection_id and m.fixture_id=a.fixture_id
  loop
   na:=lower(regexp_replace(coalesce(a.selection_key,'')||' '||coalesce(a.selection_label,''),'[^a-z0-9]+','','g'));
   nb:=lower(regexp_replace(coalesce(b.selection_key,'')||' '||coalesce(b.selection_label,''),'[^a-z0-9]+','','g'));
   oa:=null;ob:=null;ha:=null;hb:=null;
   if a.market_code in ('match_winner','half_time_result') then oa:=case when na like '%home%' or na='1' then 'home' when na like '%draw%' or na='x' then 'draw' when na like '%away%' or na='2' then 'away' end;
   elsif a.market_code='double_chance' then oa:=case when na like '%homedraw%' or na like '%1x%' then 'home_draw' when na like '%drawaway%' or na like '%x2%' then 'draw_away' when na like '%homeaway%' or na like '%12%' then 'home_away' end;
   elsif a.market_code='both_teams_score' then oa:=case when na like '%yes%' then 'yes' when na like '%no%' then 'no' end;
   elsif a.market_code='correct_score' then ha:=substring(coalesce(a.selection_label,'') from '([0-9]+)[[:space:]]*[-:][[:space:]]*([0-9]+)'); if ha is null then ha:=substring(coalesce(a.selection_key,'') from '([0-9]+)[_-]([0-9]+)'); end if;
   end if;
   if b.market_code in ('match_winner','half_time_result') then ob:=case when nb like '%home%' or nb='1' then 'home' when nb like '%draw%' or nb='x' then 'draw' when nb like '%away%' or nb='2' then 'away' end;
   elsif b.market_code='double_chance' then ob:=case when nb like '%homedraw%' or nb like '%1x%' then 'home_draw' when nb like '%drawaway%' or nb like '%x2%' then 'draw_away' when nb like '%homeaway%' or nb like '%12%' then 'home_away' end;
   elsif b.market_code='both_teams_score' then ob:=case when nb like '%yes%' then 'yes' when nb like '%no%' then 'no' end;
   elsif b.market_code='correct_score' then hb:=substring(coalesce(b.selection_label,'') from '([0-9]+)[[:space:]]*[-:][[:space:]]*([0-9]+)'); if hb is null then hb:=substring(coalesce(b.selection_key,'') from '([0-9]+)[_-]([0-9]+)'); end if;
   end if;
   if a.market_code='match_winner' and b.market_code='double_chance' then
    if (oa='home' and ob not in ('home_draw','home_away')) or (oa='draw' and ob not in ('home_draw','draw_away')) or (oa='away' and ob not in ('draw_away','home_away')) then return 'These selections contradict each other for the same match.'; end if;
   elsif a.market_code='double_chance' and b.market_code='match_winner' then
    if (ob='home' and oa not in ('home_draw','home_away')) or (ob='draw' and oa not in ('home_draw','draw_away')) or (ob='away' and oa not in ('draw_away','home_away')) then return 'These selections contradict each other for the same match.'; end if;
   end if;
   if a.market_code='correct_score' and b.market_code='match_winner' and ha is not null then
    sa:=split_part(ha,'-',1)::integer;sb:=split_part(ha,'-',2)::integer;
    if (ob='home' and sa<=sb) or (ob='draw' and sa<>sb) or (ob='away' and sa>=sb) then return 'Correct score conflicts with the match-winner selection.'; end if;
   elsif b.market_code='correct_score' and a.market_code='match_winner' and hb is not null then
    sa:=split_part(hb,'-',1)::integer;sb:=split_part(hb,'-',2)::integer;
    if (oa='home' and sa<=sb) or (oa='draw' and sa<>sb) or (oa='away' and sa>=sb) then return 'Correct score conflicts with the match-winner selection.'; end if;
   end if;
   if a.market_code='correct_score' and b.market_code='both_teams_score' and ha is not null then
    sa:=split_part(ha,'-',1)::integer;sb:=split_part(ha,'-',2)::integer;
    if (ob='yes' and (sa=0 or sb=0)) or (ob='no' and sa>0 and sb>0) then return 'Correct score conflicts with Both Teams To Score.'; end if;
   elsif b.market_code='correct_score' and a.market_code='both_teams_score' and hb is not null then
    sa:=split_part(hb,'-',1)::integer;sb:=split_part(hb,'-',2)::integer;
    if (oa='yes' and (sa=0 or sb=0)) or (oa='no' and sa>0 and sb>0) then return 'Correct score conflicts with Both Teams To Score.'; end if;
   end if;
   if a.market_code='over_under_goals' and b.market_code='over_under_goals' then
    la:=nullif(substring(coalesce(a.market_line,'')||' '||coalesce(a.selection_label,'') from '([0-9]+([.][0-9]+)?)'),'')::numeric;
    lb:=nullif(substring(coalesce(b.market_line,'')||' '||coalesce(b.selection_label,'') from '([0-9]+([.][0-9]+)?)'),'')::numeric;
    if la is not null and la=lb and ((na like '%over%' and nb like '%under%') or (na like '%under%' and nb like '%over%')) then return 'You cannot combine Over and Under for the same goal line.'; end if;
   end if;
  end loop;
 end loop;
 return null;
end;$function$;
revoke all on function app_private.yarnhub_football_builder_conflict(uuid[]) from public,anon,authenticated;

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
  or f.match_status not in ('scheduled','not_started') or f.starts_at<=now();
 if v_invalid>0 then raise exception 'One or more selections are unavailable, suspended, started or have no valid odds'; end if;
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
end;
$function$;
revoke all on function public.yarnhub_owner_football_test_bet_quote(uuid,text,bigint,uuid[]) from public,anon;
grant execute on function public.yarnhub_owner_football_test_bet_quote(uuid,text,bigint,uuid[]) to authenticated;