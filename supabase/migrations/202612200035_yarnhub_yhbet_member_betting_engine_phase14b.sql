-- YHbet Phase 14B: member-owned betting backend.
-- Member betting remains gated by football_arena_enabled and football_arena_private_test_only.
create table if not exists app_private.yarnhub_football_member_bets (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 bet_reference text not null unique,
 bet_type text not null check (bet_type in ('single','accumulator','bet_builder')),
 stake_yc bigint not null check (stake_yc between 100 and 50000),
 total_odds numeric(18,6) not null check (total_odds>1),
 potential_return_yc bigint not null check (potential_return_yc between 0 and 200000000),
 status text not null default 'open' check (status in ('open','won','lost','cashed_out','void')),
 payout_yc bigint not null default 0 check (payout_yc>=0),
 idempotency_key text not null,
 placed_at timestamptz not null default now(),
 settled_at timestamptz,
 cashout_offer_yc bigint,
 cashout_offer_expires_at timestamptz,
 cashout_updated_at timestamptz,
 unique(user_id,idempotency_key)
);
create index if not exists yarnhub_football_member_bets_user_placed_idx on app_private.yarnhub_football_member_bets(user_id,placed_at desc);
create index if not exists yarnhub_football_member_bets_status_idx on app_private.yarnhub_football_member_bets(status,placed_at desc);

create table if not exists app_private.yarnhub_football_member_bet_legs (
 id bigint generated always as identity primary key,
 bet_id uuid not null references app_private.yarnhub_football_member_bets(id) on delete cascade,
 fixture_id uuid not null references app_private.yarnhub_football_fixtures(id),
 market_id uuid not null references app_private.yarnhub_football_markets(id),
 selection_id uuid not null references app_private.yarnhub_football_market_selections(id),
 fixture_label_snapshot text not null,
 market_label_snapshot text not null,
 selection_label_snapshot text not null,
 odds_snapshot numeric(18,6) not null check (odds_snapshot>1),
 settlement_result text not null default 'pending' check (settlement_result in ('pending','won','lost','void')),
 settled_at timestamptz,
 settlement_note text,
 created_at timestamptz not null default now()
);
create index if not exists yarnhub_football_member_bet_legs_bet_idx on app_private.yarnhub_football_member_bet_legs(bet_id);

create table if not exists app_private.yarnhub_football_member_bet_audit (
 id bigint generated always as identity primary key,
 bet_id uuid references app_private.yarnhub_football_member_bets(id),
 user_id uuid references auth.users(id),
 action text not null,
 reason text not null,
 actor_id uuid,
 before_state jsonb not null default '{}'::jsonb,
 after_state jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
create index if not exists yarnhub_football_member_bet_audit_created_idx on app_private.yarnhub_football_member_bet_audit(created_at desc);

alter table app_private.yarnhub_football_member_bets enable row level security;
alter table app_private.yarnhub_football_member_bet_legs enable row level security;
alter table app_private.yarnhub_football_member_bet_audit enable row level security;
revoke all on app_private.yarnhub_football_member_bets,app_private.yarnhub_football_member_bet_legs,app_private.yarnhub_football_member_bet_audit from anon,authenticated,public;
drop policy if exists yhbet_member_bets_select_own on app_private.yarnhub_football_member_bets;
create policy yhbet_member_bets_select_own on app_private.yarnhub_football_member_bets for select to authenticated using (user_id=(select auth.uid()));
drop policy if exists yhbet_member_legs_select_own on app_private.yarnhub_football_member_bet_legs;
create policy yhbet_member_legs_select_own on app_private.yarnhub_football_member_bet_legs for select to authenticated using (exists(select 1 from app_private.yarnhub_football_member_bets b where b.id=bet_id and b.user_id=(select auth.uid())));
drop policy if exists yhbet_member_audit_select_own on app_private.yarnhub_football_member_bet_audit;
create policy yhbet_member_audit_select_own on app_private.yarnhub_football_member_bet_audit for select to authenticated using (user_id=(select auth.uid()));

create or replace function public.yarnhub_yhbet_status()
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_enabled boolean;v_test_only boolean;v_balance bigint;
begin
 if auth.uid() is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 select football_arena_enabled,football_arena_private_test_only into v_enabled,v_test_only from app_private.yarnhub_economy_settings where id=1;
 select balance into v_balance from app_private.yarnhub_bonus_wallets where user_id=auth.uid();
 return jsonb_build_object('enabled',coalesce(v_enabled,false) and not coalesce(v_test_only,true),
  'wallet_balance_yc',coalesce(v_balance,0),'min_stake_yc',100,'max_stake_yc',50000,
  'max_payout_yc',200000000,'max_selections',30,
  'message',case when coalesce(v_enabled,false) and not coalesce(v_test_only,true)
   then 'YHbet is available.' else 'Bet placement is currently disabled while provider and launch checks are completed.' end);
end;$$;
revoke all on function public.yarnhub_yhbet_status() from public,anon;
grant execute on function public.yarnhub_yhbet_status() to authenticated;

create or replace function public.yarnhub_yhbet_quote(p_bet_type text,p_stake_yc bigint,p_selection_ids uuid[])
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_settings app_private.yarnhub_economy_settings%rowtype;
 v_count int;v_total numeric:=1;v_return numeric;v_fixture_count int;v_market_count int;
 v_selections jsonb;v_invalid int;v_conflict text;v_balance bigint;
begin
 if auth.uid() is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 select * into v_settings from app_private.yarnhub_economy_settings where id=1;
 if not found or not v_settings.football_arena_enabled or v_settings.football_arena_private_test_only then raise exception 'YHbet member wagering is not enabled yet.' using errcode='55000'; end if;
 if p_bet_type not in ('single','accumulator','bet_builder') then raise exception 'Unsupported bet type'; end if;
 if p_stake_yc is null or p_stake_yc<v_settings.football_min_stake_yc or p_stake_yc>v_settings.football_max_stake_yc then raise exception 'Stake must be between % and % YC',v_settings.football_min_stake_yc,v_settings.football_max_stake_yc; end if;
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
  or m.status<>'open' or m.odds_source<>'provider' or not m.provider_verified
  or not f.is_approved or f.is_suspended or f.result_status<>'awaiting'
  or (not f.is_live and (f.match_status not in ('scheduled','not_started') or f.starts_at<=now()))
  or (f.is_live and f.match_status not in ('live','half_time','extra_time','penalties'))
  or not exists (select 1 from app_private.yarnhub_football_provider_odds_feed q
   where q.fixture_id=f.id and q.provider_key=f.provider_key
    and q.external_market_id::text||':'||coalesce(q.bookmaker_id::text,'unknown')||':'||coalesce(q.total,q.handicap,'')=m.provider_market_id
    and (q.external_odds_id::text=s.provider_selection_id or q.id::text=s.provider_selection_id)
    and q.decimal_odds=s.provider_decimal_odds and not q.is_suspended and not q.is_stopped
    and q.feed_type=case when f.is_live then 'inplay' else 'pre_match' end
    and q.received_at>=now()-interval '30 seconds' and q.received_at<=now()+interval '5 seconds'
    and (q.provider_updated_at is null or (q.provider_updated_at>=now()-interval '60 seconds' and q.provider_updated_at<=now()+interval '5 seconds')));
 if v_invalid>0 then raise exception 'One or more selections are unavailable or have stale provider odds.'; end if;
 select count(distinct m.fixture_id),count(distinct m.id),coalesce(exp(sum(ln(s.offered_decimal_odds))),1),
  jsonb_agg(jsonb_build_object('selection_id',s.id,'selection',s.selection_label,'market',m.market_label,
   'fixture',f.home_team_name||' vs '||f.away_team_name,'fixture_id',f.id,'market_id',m.id,'odds',s.offered_decimal_odds)
   order by f.starts_at,m.market_label,s.selection_label)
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
 select balance into v_balance from app_private.yarnhub_bonus_wallets where user_id=auth.uid();
 return jsonb_build_object('valid',true,'bet_type',p_bet_type,'stake_yc',p_stake_yc,'total_odds',v_total,
  'potential_return_yc',v_return,'potential_profit_yc',v_return-p_stake_yc,'wallet_balance_yc',coalesce(v_balance,0),
  'sufficient_balance',coalesce(v_balance,0)>=p_stake_yc,'selection_count',v_count,
  'selections',coalesce(v_selections,'[]'::jsonb),'margin_percent',v_settings.football_bookmaker_margin_percent);
end;$$;
revoke all on function public.yarnhub_yhbet_quote(text,bigint,uuid[]) from public,anon;
grant execute on function public.yarnhub_yhbet_quote(text,bigint,uuid[]) to authenticated;

create or replace function public.yarnhub_yhbet_place(p_bet_type text,p_stake_yc bigint,p_selection_ids uuid[],p_idempotency_key text,p_expected_total_odds numeric)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_user uuid:=auth.uid();v_quote jsonb;v_wallet app_private.yarnhub_bonus_wallets%rowtype;
 v_bet_id uuid;v_ref text;v_total numeric;v_return bigint;v_leg record;v_existing app_private.yarnhub_football_member_bets%rowtype;
begin
 if v_user is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 if p_idempotency_key is null or length(trim(p_idempotency_key)) not between 8 and 100 then raise exception 'A unique idempotency key is required'; end if;
 if p_expected_total_odds is null or p_expected_total_odds<=1 then raise exception 'Preview the bet slip before placing it'; end if;
 select * into v_wallet from app_private.yarnhub_bonus_wallets where user_id=v_user for update;
 if not found then raise exception 'YC wallet not found'; end if;
 select * into v_existing from app_private.yarnhub_football_member_bets where user_id=v_user and idempotency_key=trim(p_idempotency_key);
 if found then return jsonb_build_object('success',true,'duplicate_request',true,'bet_id',v_existing.id,'bet_reference',v_existing.bet_reference,'status',v_existing.status,'stake_yc',v_existing.stake_yc,'total_odds',v_existing.total_odds,'potential_return_yc',v_existing.potential_return_yc); end if;
 if v_wallet.wallet_frozen then raise exception 'Your YC wallet is temporarily frozen. Contact YarnHub support.'; end if;
 v_quote:=public.yarnhub_yhbet_quote(p_bet_type,p_stake_yc,p_selection_ids);
 v_total:=(v_quote->>'total_odds')::numeric;
 if v_total<>round(p_expected_total_odds,6) then raise exception 'Odds changed since your preview. Refresh the bet slip and confirm the new odds.'; end if;
 v_return:=(v_quote->>'potential_return_yc')::numeric;
 if v_wallet.balance<p_stake_yc then raise exception 'Insufficient YC balance'; end if;
 v_bet_id:=gen_random_uuid();v_ref:='YHB-'||to_char(now() at time zone 'UTC','YYYYMMDD')||'-'||upper(substr(replace(v_bet_id::text,'-',''),1,8));
 insert into app_private.yarnhub_football_member_bets(id,user_id,bet_reference,bet_type,stake_yc,total_odds,potential_return_yc,idempotency_key)
 values(v_bet_id,v_user,v_ref,p_bet_type,p_stake_yc,v_total,v_return,trim(p_idempotency_key));
 update app_private.yarnhub_bonus_wallets set balance=balance-p_stake_yc,updated_at=now() where user_id=v_user returning * into v_wallet;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key,balance_after,reference_id,metadata)
 values(v_user,'yarnhub_coins',-p_stake_yc,'bet_stake','YHbet','yhbet-stake:'||v_bet_id::text,v_wallet.balance,v_bet_id,
  jsonb_build_object('bet_reference',v_ref,'bet_type',p_bet_type,'total_odds',v_total));
 for v_leg in select s.id selection_id,s.selection_label,m.id market_id,m.market_label,m.fixture_id,
  f.home_team_name||' vs '||f.away_team_name fixture_label,s.offered_decimal_odds
  from unnest(p_selection_ids) x join app_private.yarnhub_football_market_selections s on s.id=x
  join app_private.yarnhub_football_markets m on m.id=s.market_id join app_private.yarnhub_football_fixtures f on f.id=m.fixture_id
 loop
  insert into app_private.yarnhub_football_member_bet_legs(bet_id,fixture_id,market_id,selection_id,selection_label_snapshot,market_label_snapshot,fixture_label_snapshot,odds_snapshot)
  values(v_bet_id,v_leg.fixture_id,v_leg.market_id,v_leg.selection_id,v_leg.selection_label,v_leg.market_label,v_leg.fixture_label,v_leg.offered_decimal_odds);
 end loop;
 insert into app_private.yarnhub_football_member_bet_audit(bet_id,user_id,action,reason,actor_id,before_state,after_state)
 values(v_bet_id,v_user,'bet_placed','Member placed a YHbet slip.',v_user,
  jsonb_build_object('wallet_balance_yc',v_wallet.balance+p_stake_yc),
  jsonb_build_object('wallet_balance_yc',v_wallet.balance,'bet_reference',v_ref,'stake_yc',p_stake_yc,'total_odds',v_total));
 return jsonb_build_object('success',true,'duplicate_request',false,'bet_id',v_bet_id,'bet_reference',v_ref,'status','open',
  'bet_type',p_bet_type,'stake_yc',p_stake_yc,'total_odds',v_total,'potential_return_yc',v_return,'wallet_balance_yc',v_wallet.balance);
end;$$;
revoke all on function public.yarnhub_yhbet_place(text,bigint,uuid[],text,numeric) from public,anon;
grant execute on function public.yarnhub_yhbet_place(text,bigint,uuid[],text,numeric) to authenticated;

create or replace function public.yarnhub_yhbet_my_bets(p_status text default null,p_limit integer default 50)
returns table(id uuid,bet_reference text,bet_type text,stake_yc bigint,total_odds numeric,potential_return_yc bigint,status text,payout_yc bigint,placed_at timestamptz,legs jsonb)
language plpgsql security definer set search_path=''
as $$
begin
 if auth.uid() is null then raise exception 'Sign in is required.' using errcode='28000'; end if;
 if p_status is not null and p_status not in ('open','won','lost','cashed_out','void') then raise exception 'Invalid bet status'; end if;
 return query select b.id,b.bet_reference,b.bet_type,b.stake_yc,b.total_odds,b.potential_return_yc,b.status,b.payout_yc,b.placed_at,
  coalesce((select jsonb_agg(jsonb_build_object('fixture',l.fixture_label_snapshot,'market',l.market_label_snapshot,'selection',l.selection_label_snapshot,'odds',l.odds_snapshot,'result',l.settlement_result) order by l.id)
   from app_private.yarnhub_football_member_bet_legs l where l.bet_id=b.id),'[]'::jsonb)
 from app_private.yarnhub_football_member_bets b where b.user_id=auth.uid() and b.placed_at>=now()-interval '5 days'
  and (p_status is null or b.status=p_status) order by b.placed_at desc limit greatest(1,least(coalesce(p_limit,50),100));
end;$$;
revoke all on function public.yarnhub_yhbet_my_bets(text,integer) from public,anon;
grant execute on function public.yarnhub_yhbet_my_bets(text,integer) to authenticated;
