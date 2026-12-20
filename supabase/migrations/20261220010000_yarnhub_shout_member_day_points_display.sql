create or replace function public.yarnhub_shout_list_with_points(p_limit integer default 4,p_offset integer default 0)
returns table(id bigint,user_id uuid,username text,display_name text,avatar_url text,content text,image_path text,created_at timestamptz,expires_at timestamptz,member_day_points integer)
language plpgsql security definer set search_path=''
as $function$
begin
 delete from app_private.yarnhub_shouts s where s.expires_at<=now();
 return query
 select s.id,s.user_id,p.username,p.display_name,p.avatar_url,s.content,s.image_path,s.created_at,s.expires_at,
  (coalesce(points.total_points,0)+coalesce(points.farm_sale_points,0))::integer
 from app_private.yarnhub_shouts s
 join public.profiles p on p.id=s.user_id
 left join app_private.yarnhub_member_day_points points
  on points.user_id=s.user_id and points.competition_date=(now() at time zone 'Africa/Lagos')::date
 where s.expires_at>now()
 order by s.created_at desc,s.id desc
 limit greatest(1,least(coalesce(p_limit,4),50)) offset greatest(coalesce(p_offset,0),0);
end;
$function$;
revoke all on function public.yarnhub_shout_list_with_points(integer,integer) from public;
grant execute on function public.yarnhub_shout_list_with_points(integer,integer) to anon,authenticated;
