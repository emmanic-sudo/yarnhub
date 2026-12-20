-- YHbet Phase 14C: automatic mapped market publishing and safety suspension.
alter table app_private.yarnhub_football_markets
 add column if not exists auto_suspended boolean not null default false,
 add column if not exists auto_suspend_reason text,
 add column if not exists last_auto_publish_at timestamptz;
create unique index if not exists yarnhub_football_provider_market_identity_uidx
 on app_private.yarnhub_football_markets(fixture_id,provider_market_id)
 where odds_source='provider' and provider_market_id is not null;
create table if not exists app_private.yarnhub_football_auto_market_audit(
 id bigint generated always as identity primary key,
 fixture_id uuid,market_id uuid,action text not null,provider_key text not null default 'sportmonks',
 external_market_id bigint,bookmaker_id bigint,provider_market_id text,selection_count integer,
 reason text not null,created_at timestamptz not null default now()
);
alter table app_private.yarnhub_football_auto_market_audit enable row level security;
revoke all on app_private.yarnhub_football_auto_market_audit from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.yarnhub_owner_football_auto_publish_provider_markets(p_limit integer DEFAULT 500)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_group record;v_market_id uuid;v_market_status text;v_auto_suspended boolean;
 v_selection record;v_margin numeric;v_enabled boolean;v_created integer:=0;v_opened integer:=0;
 v_refreshed integer:=0;v_suspended integer:=0;v_skipped integer:=0;v_provider_market_id text;v_reason text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 select football_arena_enabled,football_bookmaker_margin_percent into v_enabled,v_margin from app_private.yarnhub_economy_settings where id=1;
 if v_margin is null or v_margin<0 or v_margin>=50 then raise exception 'Invalid bookmaker margin setting'; end if;
 for v_group in
  select f.id fixture_id,f.is_live,q.provider_key,q.external_market_id,q.bookmaker_id,
   coalesce(q.total,q.handicap,'') market_line,q.feed_type,mp.yarnhub_market_code,mp.selection_aliases,pc.market_name,
   count(distinct regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g')) selection_count
  from app_private.yarnhub_football_provider_odds_feed q
  join app_private.yarnhub_football_fixtures f on f.id=q.fixture_id
  join app_private.yarnhub_football_provider_market_mappings mp on mp.provider_key=q.provider_key and mp.external_market_id=q.external_market_id and mp.mapping_status='approved'
  join app_private.yarnhub_football_provider_market_catalog pc on pc.provider_key=mp.provider_key and pc.external_market_id=mp.external_market_id
  join app_private.yarnhub_football_market_catalog yc on yc.market_code=mp.yarnhub_market_code and yc.enabled=true
  where q.provider_key='sportmonks' and pc.has_winning_calculations is true and f.is_approved and not f.is_suspended and f.result_status='awaiting'
   and ((f.is_live and q.feed_type='inplay' and f.match_status in ('live','half_time','extra_time','penalties'))
     or (not f.is_live and q.feed_type='pre_match' and f.match_status in ('scheduled','not_started') and f.starts_at>now()))
   and not q.is_suspended and not q.is_stopped and q.decimal_odds>1
   and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
   and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds'))
  group by f.id,f.is_live,q.provider_key,q.external_market_id,q.bookmaker_id,coalesce(q.total,q.handicap,''),q.feed_type,
   mp.yarnhub_market_code,mp.selection_aliases,pc.market_name
  having count(distinct regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'))=(select count(*) from jsonb_object_keys(mp.selection_aliases))
   and count(distinct mp.selection_aliases->>regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'))=(select count(*) from jsonb_object_keys(mp.selection_aliases))
  order by f.id,q.external_market_id limit greatest(1,least(coalesce(p_limit,500),2000))
 loop
  if not coalesce(v_enabled,false) then v_skipped:=v_skipped+1;continue;end if;
  v_provider_market_id:=v_group.external_market_id::text||':'||coalesce(v_group.bookmaker_id::text,'unknown')||':'||v_group.market_line;
  v_reason:='Automatically published from an approved provider mapping and a complete, fresh provider quote set.';
  select id,status,auto_suspended into v_market_id,v_market_status,v_auto_suspended from app_private.yarnhub_football_markets
   where fixture_id=v_group.fixture_id and provider_market_id=v_provider_market_id and odds_source='provider' for update;
  if not found then
   insert into app_private.yarnhub_football_markets(fixture_id,market_code,market_label,market_line,provider_market_id,status,
    provider_verified,odds_source,created_by,updated_by,admin_reason,auto_suspended,last_auto_publish_at)
   values(v_group.fixture_id,v_group.yarnhub_market_code,v_group.market_name,v_group.market_line,v_provider_market_id,
    'open',true,'provider',auth.uid(),auth.uid(),v_reason,false,now()) returning id into v_market_id;
   v_created:=v_created+1;
   insert into app_private.yarnhub_football_auto_market_audit(fixture_id,market_id,action,external_market_id,bookmaker_id,provider_market_id,selection_count,reason)
   values(v_group.fixture_id,v_market_id,'created_and_opened',v_group.external_market_id,v_group.bookmaker_id,v_provider_market_id,v_group.selection_count,v_reason);
  else
   if v_market_status='closed' or (v_market_status='suspended' and not coalesce(v_auto_suspended,false)) then v_skipped:=v_skipped+1;continue;end if;
   if v_market_status='draft' or (v_market_status='suspended' and coalesce(v_auto_suspended,false)) then
    update app_private.yarnhub_football_markets set status='open',provider_verified=true,auto_suspended=false,
     auto_suspend_reason=null,last_auto_publish_at=now(),updated_at=now(),updated_by=auth.uid(),admin_reason=v_reason where id=v_market_id;
    v_opened:=v_opened+1;
    insert into app_private.yarnhub_football_auto_market_audit(fixture_id,market_id,action,external_market_id,bookmaker_id,provider_market_id,selection_count,reason)
    values(v_group.fixture_id,v_market_id,'reopened_with_fresh_odds',v_group.external_market_id,v_group.bookmaker_id,v_provider_market_id,v_group.selection_count,v_reason);
   else update app_private.yarnhub_football_markets set provider_verified=true,last_auto_publish_at=now(),updated_at=now() where id=v_market_id;v_refreshed:=v_refreshed+1;end if;
  end if;
  for v_selection in
   select distinct on (regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'))
    q.id,q.external_odds_id,q.selection_label,q.decimal_odds,
    mp.selection_aliases->>regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g') selection_key
   from app_private.yarnhub_football_provider_odds_feed q
   join app_private.yarnhub_football_provider_market_mappings mp on mp.provider_key=q.provider_key and mp.external_market_id=q.external_market_id and mp.mapping_status='approved'
   where q.fixture_id=v_group.fixture_id and q.provider_key=v_group.provider_key and q.external_market_id=v_group.external_market_id
    and q.bookmaker_id is not distinct from v_group.bookmaker_id and coalesce(q.total,q.handicap,'')=v_group.market_line and q.feed_type=v_group.feed_type
    and not q.is_suspended and not q.is_stopped and q.decimal_odds>1
    and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
    and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds'))
   order by regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g'),q.received_at desc,q.id desc
  loop
   insert into app_private.yarnhub_football_market_selections(market_id,selection_key,selection_label,provider_selection_id,
    provider_decimal_odds,offered_decimal_odds,is_active,updated_at)
   values(v_market_id,v_selection.selection_key,v_selection.selection_label,coalesce(v_selection.external_odds_id::text,v_selection.id::text),
    v_selection.decimal_odds,round(1+(v_selection.decimal_odds-1)*(1-v_margin/100),4),true,now())
   on conflict(market_id,selection_key) do update set selection_label=excluded.selection_label,provider_selection_id=excluded.provider_selection_id,
    provider_decimal_odds=excluded.provider_decimal_odds,offered_decimal_odds=excluded.offered_decimal_odds,is_active=true,updated_at=now();
  end loop;
  update app_private.yarnhub_football_market_selections s set is_active=false,updated_at=now()
   where s.market_id=v_market_id and not exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
    where q.fixture_id=v_group.fixture_id and q.provider_key=v_group.provider_key and q.external_market_id=v_group.external_market_id
     and q.bookmaker_id is not distinct from v_group.bookmaker_id and coalesce(q.total,q.handicap,'')=v_group.market_line and q.feed_type=v_group.feed_type
     and regexp_replace(lower(btrim(q.selection_label)),'[^a-z0-9]+','','g')=regexp_replace(lower(btrim(s.selection_label)),'[^a-z0-9]+','','g')
     and not q.is_suspended and not q.is_stopped and q.received_at>=now()-interval '30 seconds'
     and (q.provider_updated_at is null or q.provider_updated_at>=now()-interval '60 seconds'));
 end loop;
 update app_private.yarnhub_football_markets m set status='suspended',auto_suspended=true,
  auto_suspend_reason='Provider odds missing, suspended or stale; automatic safety suspension.',updated_at=now()
 from app_private.yarnhub_football_fixtures f
 where f.id=m.fixture_id and m.odds_source='provider' and m.status='open' and m.provider_verified
  and (not exists(select 1 from app_private.yarnhub_football_market_selections s where s.market_id=m.id and s.is_active)
   or exists(select 1 from app_private.yarnhub_football_market_selections s where s.market_id=m.id and s.is_active
    and not exists(select 1 from app_private.yarnhub_football_provider_odds_feed q
     where q.fixture_id=m.fixture_id and q.provider_key=f.provider_key
      and q.external_market_id::text||':'||coalesce(q.bookmaker_id::text,'unknown')||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
      and coalesce(q.external_odds_id::text,q.id::text)=s.provider_selection_id and q.decimal_odds=s.provider_decimal_odds
      and not q.is_suspended and not q.is_stopped and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
      and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
      and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds')))));
 get diagnostics v_suspended=row_count;
 return jsonb_build_object('success',true,'created',v_created,'opened',v_opened,'refreshed',v_refreshed,'suspended',v_suspended,'skipped',v_skipped,
  'note','Only complete, fresh and explicitly mapped provider markets are automatically opened.');
end;$function$

revoke all on function public.yarnhub_owner_football_auto_publish_provider_markets(integer) from public,anon;
grant execute on function public.yarnhub_owner_football_auto_publish_provider_markets(integer) to authenticated;
CREATE OR REPLACE FUNCTION app_private.yarnhub_football_suspend_markets_on_live_transition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if (new.is_live and not old.is_live)
    or (new.match_status in ('finished','postponed','cancelled','abandoned') and new.match_status is distinct from old.match_status) then
  update app_private.yarnhub_football_markets set status='suspended',updated_at=now(),updated_by=null,
   auto_suspended=true,
   auto_suspend_reason=case when new.is_live then 'Automatically suspended at live transition pending fresh in-play odds.'
    else 'Automatically suspended after provider match-state update.' end,
   admin_reason=case when new.is_live then 'Automatically suspended at live match transition; fresh in-play odds required.'
    else 'Automatically suspended after provider match-state update.' end
  where fixture_id=new.id and status='open';
 end if;
 if new.match_status in ('finished','postponed','cancelled','abandoned') then new.is_suspended:=true; end if;
 if new.is_live then new.last_provider_live_update_at:=now(); end if;
 return new;
end;$function$

CREATE OR REPLACE FUNCTION public.yarnhub_owner_football_market_control(p_market_id uuid, p_status text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_market app_private.yarnhub_football_markets%rowtype;v_fixture app_private.yarnhub_football_fixtures%rowtype;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_status not in ('draft','open','suspended','closed') or char_length(trim(coalesce(p_reason,'')))<3 then raise exception 'Valid market state and reason are required'; end if;
 select * into v_market from app_private.yarnhub_football_markets where id=p_market_id for update;
 if not found then raise exception 'Market not found'; end if;
 select * into v_fixture from app_private.yarnhub_football_fixtures where id=v_market.fixture_id;
 if p_status='open' and (not v_fixture.is_approved or v_fixture.is_suspended or v_fixture.is_live or v_fixture.starts_at<=now() or v_fixture.match_status not in ('scheduled','not_started')) then raise exception 'Only approved, unsuspended, not-started fixtures can open a test market'; end if;
 if p_status='open' and (select count(*) from app_private.yarnhub_football_market_selections where market_id=p_market_id and is_active and offered_decimal_odds>1)<2 then raise exception 'At least two priced selections are required'; end if;
 update app_private.yarnhub_football_markets set status=p_status,updated_by=auth.uid(),updated_at=now(),
  admin_reason=trim(p_reason),auto_suspended=false,auto_suspend_reason=null where id=p_market_id;
 if v_market.odds_source='provider' then
  insert into app_private.yarnhub_football_auto_market_audit(fixture_id,market_id,action,provider_market_id,reason)
  values(v_market.fixture_id,p_market_id,'owner_override_'||p_status,v_market.provider_market_id,trim(p_reason));
 else
  insert into app_private.yarnhub_football_test_bet_audit(action,reason,actor_id,before_state,after_state)
  values('test_market_status_changed',trim(p_reason),auth.uid(),
   jsonb_build_object('market_id',p_market_id,'status',v_market.status),
   jsonb_build_object('market_id',p_market_id,'status',p_status));
 end if;
 return jsonb_build_object('success',true,'status',p_status);
end;$function$

revoke all on function public.yarnhub_owner_football_market_control(uuid,text,text) from public,anon;
grant execute on function public.yarnhub_owner_football_market_control(uuid,text,text) to authenticated;
