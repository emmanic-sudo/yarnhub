CREATE OR REPLACE FUNCTION app_private.yarnhub_rank_forum_contribution()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'app_private', 'pg_temp'
AS $function$
declare
  uid uuid;
  points integer;
begin
  if tg_table_name='forum_topics' then
    uid:=new.author_id;
    points:=3;
  else
    uid:=new.author_id;
    points:=1;
  end if;

  insert into public.yarnhub_member_rank_progress
    (user_id,lifetime_points,seasonal_points,forum_contributions)
  values(uid,points,points,1)
  on conflict(user_id) do update set
    lifetime_points=public.yarnhub_member_rank_progress.lifetime_points+points,
    seasonal_points=public.yarnhub_member_rank_progress.seasonal_points+points,
    forum_contributions=public.yarnhub_member_rank_progress.forum_contributions+1,
    updated_at=now();

  perform app_private.yarnhub_refresh_member_rank(uid);
  return new;
end
$function$;

DO $backfill$
DECLARE
  v_owner uuid;
  v_count integer;
BEGIN
  SELECT user_id INTO v_owner
  FROM app_private.yarnhub_platform_roles
  WHERE role='owner'
  LIMIT 1;

  IF v_owner IS NULL THEN
    RAISE EXCEPTION 'Permanent Owner account is not configured';
  END IF;

  SELECT count(*) INTO v_count
  FROM app_private.yarnhub_owner_forum_autopost_log l
  JOIN public.forum_topics t ON t.id=l.topic_id
  WHERE t.author_id=v_owner;

  IF v_count > 0 THEN
    INSERT INTO public.yarnhub_member_rank_progress
      (user_id,lifetime_points,seasonal_points,forum_contributions)
    VALUES(v_owner,v_count*3,v_count*3,v_count)
    ON CONFLICT(user_id) DO UPDATE SET
      lifetime_points=public.yarnhub_member_rank_progress.lifetime_points+(v_count*3),
      seasonal_points=public.yarnhub_member_rank_progress.seasonal_points+(v_count*3),
      forum_contributions=public.yarnhub_member_rank_progress.forum_contributions+v_count,
      updated_at=now();

    PERFORM app_private.yarnhub_refresh_member_rank(v_owner);
  END IF;
END
$backfill$;
