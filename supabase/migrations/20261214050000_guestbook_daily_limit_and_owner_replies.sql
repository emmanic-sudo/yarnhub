-- YarnHub Guestbook: one entry per visitor/profile per Lagos day, owner replies, separate full page.
create unique index if not exists profile_guestbook_one_per_day_idx
on public.profile_guestbook (profile_user_id,author_id,((created_at at time zone 'Africa/Lagos')::date));
create table if not exists public.profile_guestbook_replies (
 id uuid primary key default gen_random_uuid(),
 guestbook_entry_id uuid not null unique references public.profile_guestbook(id) on delete cascade,
 profile_user_id uuid not null references public.profiles(id) on delete cascade,
 author_id uuid not null references public.profiles(id) on delete cascade,
 message text not null check(char_length(message) between 1 and 1000),
 created_at timestamptz not null default now(),
 constraint profile_guestbook_reply_owner_check check(profile_user_id=author_id)
);
create index if not exists profile_guestbook_replies_profile_idx on public.profile_guestbook_replies(profile_user_id,created_at desc);
alter table public.profile_guestbook_replies enable row level security;
drop policy if exists "Guestbook replies are publicly readable" on public.profile_guestbook_replies;
create policy "Guestbook replies are publicly readable" on public.profile_guestbook_replies for select to anon,authenticated using(true);
revoke insert,update,delete on public.profile_guestbook_replies from anon,authenticated;
grant select on public.profile_guestbook_replies to anon,authenticated;
drop policy if exists "Signed in members can sign guestbooks" on public.profile_guestbook;
revoke insert,update on public.profile_guestbook from anon,authenticated;
grant select,delete on public.profile_guestbook to anon,authenticated;
create or replace function public.yarnhub_sign_guestbook(p_profile_user_id uuid,p_message text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid(); v_message text:=btrim(coalesce(p_message,'')); v_now timestamptz:=clock_timestamp(); v_existing uuid;
begin
 if v_actor is null then raise exception 'Sign in to leave a guestbook message'; end if;
 if p_profile_user_id is null or p_profile_user_id=v_actor then raise exception 'You cannot sign your own guestbook'; end if;
 if char_length(v_message)<1 or char_length(v_message)>1000 then raise exception 'Message must be between 1 and 1000 characters'; end if;
 if not exists(select 1 from public.profiles where id=p_profile_user_id) then raise exception 'Member not found'; end if;
 if exists(select 1 from public.profiles where id=p_profile_user_id and coalesce(premium_lock_guestbook,false)) then raise exception 'This member has locked their guestbook'; end if;
 perform pg_advisory_xact_lock(hashtextextended(v_actor::text||':'||p_profile_user_id::text,0));
 select id into v_existing from public.profile_guestbook where profile_user_id=p_profile_user_id and author_id=v_actor
 and (created_at at time zone 'Africa/Lagos')::date=(v_now at time zone 'Africa/Lagos')::date limit 1;
 if v_existing is not null then return jsonb_build_object('success',false,'reason','daily_limit','message','You have already signed this guestbook today. You can leave another message tomorrow.'); end if;
 insert into public.profile_guestbook(profile_user_id,author_id,message,created_at) values(p_profile_user_id,v_actor,v_message,v_now);
 return jsonb_build_object('success',true);
end; $$;
revoke all on function public.yarnhub_sign_guestbook(uuid,text) from public,anon;
grant execute on function public.yarnhub_sign_guestbook(uuid,text) to authenticated;
create or replace function public.yarnhub_reply_guestbook(p_entry_id uuid,p_message text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare v_actor uuid:=auth.uid(); v_profile_user_id uuid; v_message text:=btrim(coalesce(p_message,''));
begin
 if v_actor is null then raise exception 'Sign in to reply'; end if;
 if char_length(v_message)<1 or char_length(v_message)>1000 then raise exception 'Reply must be between 1 and 1000 characters'; end if;
 select profile_user_id into v_profile_user_id from public.profile_guestbook where id=p_entry_id;
 if v_profile_user_id is null then raise exception 'Guestbook entry not found'; end if;
 if v_profile_user_id<>v_actor then raise exception 'Only the profile owner can reply to this guestbook entry'; end if;
 insert into public.profile_guestbook_replies(guestbook_entry_id,profile_user_id,author_id,message) values(p_entry_id,v_profile_user_id,v_actor,v_message) on conflict(guestbook_entry_id) do nothing;
 if not found then return jsonb_build_object('success',false,'reason','already_replied'); end if;
 return jsonb_build_object('success',true);
end; $$;
revoke all on function public.yarnhub_reply_guestbook(uuid,text) from public,anon;
grant execute on function public.yarnhub_reply_guestbook(uuid,text) to authenticated;
