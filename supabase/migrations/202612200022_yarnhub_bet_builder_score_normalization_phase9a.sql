create or replace function app_private.yarnhub_football_builder_conflict(p_selection_ids uuid[])
returns text language plpgsql stable security definer set search_path=''
as $function$
declare a record;b record;na text;nb text;oa text;ob text;sa integer;sb integer;la numeric;lb numeric;ha text;hb text;ha_norm text;hb_norm text;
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
   oa:=null;ob:=null;ha:=null;hb:=null;ha_norm:=null;hb_norm:=null;
   if a.market_code in ('match_winner','half_time_result') then oa:=case when na like '%home%' or na='1' then 'home' when na like '%draw%' or na='x' then 'draw' when na like '%away%' or na='2' then 'away' end;
   elsif a.market_code='double_chance' then oa:=case when na like '%homedraw%' or na like '%1x%' then 'home_draw' when na like '%drawaway%' or na like '%x2%' then 'draw_away' when na like '%homeaway%' or na like '%12%' then 'home_away' end;
   elsif a.market_code='both_teams_score' then oa:=case when na like '%yes%' then 'yes' when na like '%no%' then 'no' end;
   elsif a.market_code='correct_score' then ha:=substring(coalesce(a.selection_label,'') from '[0-9]+[[:space:]]*[-:][[:space:]]*[0-9]+'); if ha is null then ha:=substring(coalesce(a.selection_key,'') from '[0-9]+[_-][0-9]+'); end if;
   end if;
   if b.market_code in ('match_winner','half_time_result') then ob:=case when nb like '%home%' or nb='1' then 'home' when nb like '%draw%' or nb='x' then 'draw' when nb like '%away%' or nb='2' then 'away' end;
   elsif b.market_code='double_chance' then ob:=case when nb like '%homedraw%' or nb like '%1x%' then 'home_draw' when nb like '%drawaway%' or nb like '%x2%' then 'draw_away' when nb like '%homeaway%' or nb like '%12%' then 'home_away' end;
   elsif b.market_code='both_teams_score' then ob:=case when nb like '%yes%' then 'yes' when nb like '%no%' then 'no' end;
   elsif b.market_code='correct_score' then hb:=substring(coalesce(b.selection_label,'') from '[0-9]+[[:space:]]*[-:][[:space:]]*[0-9]+'); if hb is null then hb:=substring(coalesce(b.selection_key,'') from '[0-9]+[_-][0-9]+'); end if;
   end if;
   if a.market_code='match_winner' and b.market_code='double_chance' then
    if (oa='home' and ob not in ('home_draw','home_away')) or (oa='draw' and ob not in ('home_draw','draw_away')) or (oa='away' and ob not in ('draw_away','home_away')) then return 'These selections contradict each other for the same match.'; end if;
   elsif a.market_code='double_chance' and b.market_code='match_winner' then
    if (ob='home' and oa not in ('home_draw','home_away')) or (ob='draw' and oa not in ('home_draw','draw_away')) or (ob='away' and oa not in ('draw_away','home_away')) then return 'These selections contradict each other for the same match.'; end if;
   end if;
   if a.market_code='correct_score' and b.market_code='match_winner' and ha is not null then
    ha_norm:=replace(replace(replace(ha,' ',''),':','-'),'_','-');sa:=split_part(ha_norm,'-',1)::integer;sb:=split_part(ha_norm,'-',2)::integer;
    if (ob='home' and sa<=sb) or (ob='draw' and sa<>sb) or (ob='away' and sa>=sb) then return 'Correct score conflicts with the match-winner selection.'; end if;
   elsif b.market_code='correct_score' and a.market_code='match_winner' and hb is not null then
    hb_norm:=replace(replace(replace(hb,' ',''),':','-'),'_','-');sa:=split_part(hb_norm,'-',1)::integer;sb:=split_part(hb_norm,'-',2)::integer;
    if (oa='home' and sa<=sb) or (oa='draw' and sa<>sb) or (oa='away' and sa>=sb) then return 'Correct score conflicts with the match-winner selection.'; end if;
   end if;
   if a.market_code='correct_score' and b.market_code='both_teams_score' and ha is not null then
    ha_norm:=replace(replace(replace(ha,' ',''),':','-'),'_','-');sa:=split_part(ha_norm,'-',1)::integer;sb:=split_part(ha_norm,'-',2)::integer;
    if (ob='yes' and (sa=0 or sb=0)) or (ob='no' and sa>0 and sb>0) then return 'Correct score conflicts with Both Teams To Score.'; end if;
   elsif b.market_code='correct_score' and a.market_code='both_teams_score' and hb is not null then
    hb_norm:=replace(replace(replace(hb,' ',''),':','-'),'_','-');sa:=split_part(hb_norm,'-',1)::integer;sb:=split_part(hb_norm,'-',2)::integer;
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