-- Use Africa/Lagos as the Member of the Day calendar for claims, ranking and settlement.
create or replace function app_private.yarnhub_claim_bonus(p_user_id uuid)
returns table(ok boolean,balance integer,next_available_at timestamptz,wait_seconds integer)
language plpgsql security definer set search_path to ''
as $function$
declare w app_private.yarnhub_bonus_wallets%rowtype; claim_id bigint;
begin
 if p_user_id=(select id from public.profiles where username='system_1') then raise exception 'YarnHub System is a game bot and cannot claim member bonuses'; end if;
 insert into app_private.yarnhub_bonus_wallets(user_id,balance,next_available_at) values(p_user_id,0,now()+interval '30 minutes') on conflict(user_id) do nothing;
 select * into w from app_private.yarnhub_bonus_wallets where user_id=p_user_id for update;
 if w.next_available_at is null or w.next_available_at>now() then
  return query select false,w.balance,w.next_available_at,greatest(1,ceil(extract(epoch from(w.next_available_at-now())))::integer); return;
 end if;
 update app_private.yarnhub_bonus_wallets bw set balance=bw.balance+200,next_available_at=now()+interval '30 minutes',updated_at=now() where bw.user_id=p_user_id returning bw.* into w;
 insert into app_private.yarnhub_bonus_claims(user_id,amount) values(p_user_id,200) returning id into claim_id;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key) values(p_user_id,'credits',200,'claim','30-minute bonus','credit-claim-'||claim_id);
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,credit_claim_points) values((now() at time zone 'Africa/Lagos')::date,p_user_id,3)
 on conflict(competition_date,user_id) do update set credit_claim_points=app_private.yarnhub_member_day_points.credit_claim_points+3,updated_at=now();
 return query select true,w.balance,w.next_available_at,0;
end;$function$;

create or replace function app_private.yarnhub_claim_gold(p_user_id uuid)
returns table(ok boolean,balance bigint,next_available_at timestamptz,wait_seconds integer)
language plpgsql security definer set search_path to ''
as $function$
declare w app_private.yarnhub_gold_wallets%rowtype; claim_id bigint;
begin
 if p_user_id=(select id from public.profiles where username='system_1') then raise exception 'YarnHub System is a game bot and cannot claim member bonuses'; end if;
 insert into app_private.yarnhub_gold_wallets(user_id,balance,next_available_at) values(p_user_id,0,now()+interval '30 minutes') on conflict(user_id) do nothing;
 select * into w from app_private.yarnhub_gold_wallets where user_id=p_user_id for update;
 if w.next_available_at is null or w.next_available_at>now() then
  return query select false,w.balance,w.next_available_at,greatest(1,ceil(extract(epoch from(w.next_available_at-now())))::integer); return;
 end if;
 update app_private.yarnhub_gold_wallets gw set balance=gw.balance+3,next_available_at=now()+interval '30 minutes',updated_at=now() where gw.user_id=p_user_id returning gw.* into w;
 insert into app_private.yarnhub_gold_claims(user_id,amount) values(p_user_id,3) returning id into claim_id;
 insert into app_private.yarnhub_wallet_transactions(user_id,currency,amount,transaction_type,source,source_key) values(p_user_id,'gold_coins',3,'claim','30-minute Gold Coin bonus','gold-claim-'||claim_id);
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,gold_claim_points) values((now() at time zone 'Africa/Lagos')::date,p_user_id,2)
 on conflict(competition_date,user_id) do update set gold_claim_points=app_private.yarnhub_member_day_points.gold_claim_points+2,updated_at=now();
 return query select true,w.balance,w.next_available_at,0;
end;$function$;

create or replace function public.yarnhub_get_member_day_page(p_page integer default 1)
returns table(rank bigint,user_id uuid,username text,display_name text,country text,total_points integer,total_members bigint,total_pages integer,current_page integer)
language plpgsql security definer set search_path to ''
as $function$
declare v_page integer:=greatest(coalesce(p_page,1),1); v_total bigint;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select count(*) into v_total from app_private.yarnhub_member_day_points points where points.competition_date=(now() at time zone 'Africa/Lagos')::date and points.user_id<>(select sp.id from public.profiles sp where sp.username='system_1');
 v_page:=least(v_page,greatest(1,ceil(v_total::numeric/10)::integer));
 return query with ranked as(
  select row_number() over(order by(points.total_points+points.farm_sale_points) desc,points.updated_at asc,points.user_id) row_rank,
   mp.id,mp.username,mp.display_name,mp.country,(points.total_points+points.farm_sale_points)::integer combined_points
  from app_private.yarnhub_member_day_points points join public.profiles mp on mp.id=points.user_id
  where points.competition_date=(now() at time zone 'Africa/Lagos')::date and points.user_id<>(select sp.id from public.profiles sp where sp.username='system_1')
 )
 select ranked.row_rank,ranked.id,ranked.username,ranked.display_name,ranked.country,ranked.combined_points,v_total,greatest(1,ceil(v_total::numeric/10)::integer),v_page
 from ranked where ranked.row_rank>(v_page-1)*10 and ranked.row_rank<=v_page*10 order by ranked.row_rank;
end;$function$;

create or replace function public.yarnhub_get_member_day_leaderboard()
returns table(rank bigint,user_id uuid,username text,display_name text,country text,total_points integer,credit_claim_points integer,gold_claim_points integer)
language sql security definer set search_path to ''
as $function$
 select row_number() over(order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id),p.user_id,pr.username,pr.display_name,pr.country,(p.total_points+p.farm_sale_points)::integer,p.credit_claim_points,p.gold_claim_points
 from app_private.yarnhub_member_day_points p join public.profiles pr on pr.id=p.user_id
 where p.competition_date=(now() at time zone 'Africa/Lagos')::date and p.user_id<>(select id from public.profiles where username='system_1')
 order by(p.total_points+p.farm_sale_points) desc,p.updated_at asc,p.user_id limit 10;
$function$;

-- Re-date recent UTC-assigned points using the timestamp's Lagos date.
with misdated as (
 select competition_date,user_id,(updated_at at time zone 'Africa/Lagos')::date correct_date,credit_claim_points,gold_claim_points,farm_sale_points,updated_at
 from app_private.yarnhub_member_day_points
 where competition_date<>(updated_at at time zone 'Africa/Lagos')::date and updated_at>=now()-interval '36 hours'
), merged as (
 insert into app_private.yarnhub_member_day_points(competition_date,user_id,credit_claim_points,gold_claim_points,farm_sale_points,updated_at)
 select correct_date,user_id,credit_claim_points,gold_claim_points,farm_sale_points,updated_at from misdated
 on conflict(competition_date,user_id) do update set
  credit_claim_points=app_private.yarnhub_member_day_points.credit_claim_points+excluded.credit_claim_points,
  gold_claim_points=app_private.yarnhub_member_day_points.gold_claim_points+excluded.gold_claim_points,
  farm_sale_points=app_private.yarnhub_member_day_points.farm_sale_points+excluded.farm_sale_points,
  updated_at=greatest(app_private.yarnhub_member_day_points.updated_at,excluded.updated_at)
 returning 1
)
delete from app_private.yarnhub_member_day_points p using misdated m where p.competition_date=m.competition_date and p.user_id=m.user_id;

select cron.unschedule(1);
select cron.schedule('yarnhub-member-day-lagos-reset','0 23 * * *','select app_private.yarnhub_settle_member_day((now() at time zone ''Africa/Lagos'')::date - 1);');
