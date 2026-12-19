begin;
create or replace function public.yarnhub_owner_economy_leaderboard()
returns table(rank_number bigint,user_id uuid,username text,display_name text,avatar_url text,yc_balance bigint,wallet_frozen boolean)
language plpgsql security definer set search_path=''
as $function$
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 return query select row_number() over(order by w.balance desc,p.username asc),p.id,p.username,p.display_name,p.avatar_url,w.balance,w.wallet_frozen
 from app_private.yarnhub_bonus_wallets w join public.profiles p on p.id=w.user_id
 where w.balance>0 and p.username<>'system_1'
 order by w.balance desc,p.username asc limit 10;
end;$function$;

create or replace function public.yarnhub_richest_members()
returns table(rank_number bigint,username text,display_name text,avatar_url text,yc_balance bigint,rank_name text,is_immortal boolean)
language sql stable security definer set search_path=''
as $function$
 select row_number() over(order by w.balance desc,p.username asc),p.username,p.display_name,p.avatar_url,w.balance,
 case when exists(select 1 from public.yarnhub_special_status_awards s where s.user_id=p.id and s.status_name='Immortal' and s.is_active) then 'Immortal'
 else case coalesce(r.current_rank,1)
  when 1 then 'Newbie' when 2 then 'Explorer' when 3 then 'Regular' when 4 then 'Rising Star'
  when 5 then 'Elite' when 6 then 'Champion' when 7 then 'Legend' when 8 then 'Overlord'
  when 9 then 'Sovereign' when 10 then 'Unstoppable' else 'Newbie' end end,
 exists(select 1 from public.yarnhub_special_status_awards s where s.user_id=p.id and s.status_name='Immortal' and s.is_active)
 from app_private.yarnhub_bonus_wallets w join public.profiles p on p.id=w.user_id
 left join public.yarnhub_member_rank_progress r on r.user_id=p.id
 where w.balance>0 and p.username<>'system_1'
 order by w.balance desc,p.username asc limit 10;
$function$;
commit;