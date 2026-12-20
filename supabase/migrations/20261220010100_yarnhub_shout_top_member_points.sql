create or replace function public.yarnhub_shout_top_with_points()
returns table(id bigint,user_id uuid,username text,display_name text,avatar_url text,content text,image_path text,created_at timestamptz,expires_at timestamptz,like_count bigint,comment_count bigint,member_day_points integer)
language sql stable security definer set search_path=''
as $function$
 select s.id,s.user_id,p.username,p.display_name,p.avatar_url,s.content,s.image_path,s.created_at,s.expires_at,
  (select count(*) from app_private.yarnhub_shout_likes l where l.shout_id=s.id),
  (select count(*) from app_private.yarnhub_shout_comments c where c.shout_id=s.id),
  (coalesce(points.total_points,0)+coalesce(points.farm_sale_points,0))::integer
 from app_private.yarnhub_shouts s
 join public.profiles p on p.id=s.user_id
 left join app_private.yarnhub_member_day_points points
  on points.user_id=s.user_id and points.competition_date=(now() at time zone 'Africa/Lagos')::date
 where s.expires_at>now()
 order by (select count(*) from app_private.yarnhub_shout_likes l where l.shout_id=s.id) desc,s.created_at desc,s.id desc
 limit 1
$function$;
revoke all on function public.yarnhub_shout_top_with_points() from public;
grant execute on function public.yarnhub_shout_top_with_points() to anon,authenticated;
