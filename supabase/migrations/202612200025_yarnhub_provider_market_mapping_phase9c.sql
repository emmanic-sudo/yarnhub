create table if not exists app_private.yarnhub_football_provider_market_catalog (
 provider_key text not null check(provider_key='sportmonks'),
 external_market_id bigint not null,
 market_name text not null,
 developer_name text,
 has_winning_calculations boolean,
 raw_data jsonb not null default '{}'::jsonb,
 discovered_at timestamptz not null default now(),
 primary key(provider_key,external_market_id)
);
create table if not exists app_private.yarnhub_football_provider_market_mappings (
 provider_key text not null check(provider_key='sportmonks'),
 external_market_id bigint not null,
 yarnhub_market_code text not null references app_private.yarnhub_football_market_catalog(market_code),
 selection_aliases jsonb not null default '{}'::jsonb check(jsonb_typeof(selection_aliases)='object'),
 mapping_status text not null default 'candidate' check(mapping_status in ('candidate','approved','disabled')),
 admin_reason text not null,
 updated_by uuid,
 updated_at timestamptz not null default now(),
 primary key(provider_key,external_market_id),
 foreign key(provider_key,external_market_id) references app_private.yarnhub_football_provider_market_catalog(provider_key,external_market_id) on delete cascade
);
create table if not exists app_private.yarnhub_football_provider_mapping_audit (
 id bigint generated always as identity primary key,
 provider_key text not null,
 external_market_id bigint not null,
 yarnhub_market_code text,
 mapping_status text not null,
 selection_aliases jsonb not null,
 reason text not null,
 changed_by uuid,
 created_at timestamptz not null default now()
);
alter table app_private.yarnhub_football_provider_market_catalog enable row level security;
alter table app_private.yarnhub_football_provider_market_mappings enable row level security;
alter table app_private.yarnhub_football_provider_mapping_audit enable row level security;
revoke all on app_private.yarnhub_football_provider_market_catalog,app_private.yarnhub_football_provider_market_mappings,app_private.yarnhub_football_provider_mapping_audit from public,anon,authenticated;

create or replace function public.yarnhub_owner_football_ingest_market_catalog(p_catalogue jsonb)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v jsonb;v_count integer:=0;v_id bigint;v_name text;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if jsonb_typeof(p_catalogue)<>'array' or jsonb_array_length(p_catalogue)>1000 then raise exception 'Invalid market catalogue payload'; end if;
 for v in select value from jsonb_array_elements(p_catalogue) loop
  v_id:=nullif(v->>'id','')::bigint;v_name:=nullif(v->>'name','');
  if v_id is null or v_name is null then continue; end if;
  insert into app_private.yarnhub_football_provider_market_catalog(provider_key,external_market_id,market_name,developer_name,has_winning_calculations,raw_data,discovered_at)
  values('sportmonks',v_id,v_name,nullif(v->>'developer_name',''),nullif(v->>'has_winning_calculations','')::boolean,v,now())
  on conflict(provider_key,external_market_id) do update set market_name=excluded.market_name,developer_name=excluded.developer_name,
   has_winning_calculations=excluded.has_winning_calculations,raw_data=excluded.raw_data,discovered_at=now();
  v_count:=v_count+1;
 end loop;
 return jsonb_build_object('success',true,'markets_upserted',v_count);
end;$function$;

create or replace function public.yarnhub_owner_football_set_market_mapping(
 p_external_market_id bigint,p_market_code text,p_selection_aliases jsonb,p_approved boolean,p_reason text
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_status text;v_alias_count integer;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_external_market_id is null or length(btrim(coalesce(p_reason,'')))<3 then raise exception 'Provider market and a clear reason are required'; end if;
 if not exists(select 1 from app_private.yarnhub_football_provider_market_catalog where provider_key='sportmonks' and external_market_id=p_external_market_id) then raise exception 'Refresh the provider market catalogue before mapping'; end if;
 if not exists(select 1 from app_private.yarnhub_football_market_catalog where market_code=p_market_code) then raise exception 'Unknown YarnHub market code'; end if;
 if jsonb_typeof(p_selection_aliases)<>'object' then raise exception 'Selection aliases must be a JSON object'; end if;
 select count(*) into v_alias_count from jsonb_each_text(p_selection_aliases);
 if v_alias_count<1 or v_alias_count>100 then raise exception 'Add between 1 and 100 explicit selection aliases'; end if;
 if exists(select 1 from jsonb_each_text(p_selection_aliases) e where length(regexp_replace(lower(btrim(e.key)),'[^a-z0-9]+','','g'))=0 or length(btrim(e.value))=0 or length(btrim(e.value))>80) then raise exception 'Selection alias keys and values must be valid non-empty text'; end if;
 v_status:=case when p_approved then 'approved' else 'candidate' end;
 insert into app_private.yarnhub_football_provider_market_mappings(provider_key,external_market_id,yarnhub_market_code,selection_aliases,mapping_status,admin_reason,updated_by,updated_at)
 values('sportmonks',p_external_market_id,p_market_code,p_selection_aliases,v_status,btrim(p_reason),auth.uid(),now())
 on conflict(provider_key,external_market_id) do update set yarnhub_market_code=excluded.yarnhub_market_code,
 selection_aliases=excluded.selection_aliases,mapping_status=excluded.mapping_status,admin_reason=excluded.admin_reason,
 updated_by=excluded.updated_by,updated_at=now();
 insert into app_private.yarnhub_football_provider_mapping_audit(provider_key,external_market_id,yarnhub_market_code,mapping_status,selection_aliases,reason,changed_by)
 values('sportmonks',p_external_market_id,p_market_code,v_status,p_selection_aliases,btrim(p_reason),auth.uid());
 return jsonb_build_object('success',true,'external_market_id',p_external_market_id,'market_code',p_market_code,'status',v_status);
end;$function$;

create or replace function public.yarnhub_owner_football_provider_feed(p_limit integer default 60)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_quotes jsonb;v_events jsonb;v_summary jsonb;v_catalogue jsonb;v_mappings jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 p_limit:=greatest(1,least(coalesce(p_limit,60),150));
 select jsonb_build_object(
  'prematch_quotes',(select count(*) from app_private.yarnhub_football_provider_odds_feed where feed_type='pre_match'),
  'inplay_quotes',(select count(*) from app_private.yarnhub_football_provider_odds_feed where feed_type='inplay'),
  'events',(select count(*) from app_private.yarnhub_football_fixture_events),
  'provider_markets',(select count(*) from app_private.yarnhub_football_provider_market_catalog),
  'approved_market_mappings',(select count(*) from app_private.yarnhub_football_provider_market_mappings where mapping_status='approved'),
  'unmapped_provider_markets',(select count(*) from app_private.yarnhub_football_provider_market_catalog c left join app_private.yarnhub_football_provider_market_mappings m using(provider_key,external_market_id) where m.external_market_id is null)
 ) into v_summary;
 select coalesce(jsonb_agg(to_jsonb(q) order by q.received_at desc),'[]'::jsonb) into v_quotes from (
  select f.home_team_name,f.away_team_name,o.feed_type,o.market_name,o.selection_label,o.decimal_odds,o.total,
   o.bookmaker_name,o.is_suspended,o.is_stopped,o.received_at,o.provider_updated_at,o.external_market_id,o.external_odds_id,
   m.yarnhub_market_code,
   case when m.external_market_id is null then 'unmapped' else m.mapping_status end mapping_status,
   case when m.mapping_status='approved' then coalesce(m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label)),'[^a-z0-9]+','','g'),
    m.selection_aliases->>regexp_replace(lower(btrim(o.selection_label||' '||coalesce(o.total,'')),'[^a-z0-9]+','','g')) ) end mapped_selection_key
  from app_private.yarnhub_football_provider_odds_feed o
  join app_private.yarnhub_football_fixtures f on f.id=o.fixture_id
  left join app_private.yarnhub_football_provider_market_mappings m on m.provider_key=o.provider_key and m.external_market_id=o.external_market_id
  order by o.received_at desc limit p_limit
 ) q;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.discovered_at desc),'[]'::jsonb) into v_catalogue from (
  select c.external_market_id,c.market_name,c.developer_name,c.has_winning_calculations,c.discovered_at,
   m.yarnhub_market_code,m.selection_aliases,coalesce(m.mapping_status,'unmapped') mapping_status,m.admin_reason
  from app_private.yarnhub_football_provider_market_catalog c
  left join app_private.yarnhub_football_provider_market_mappings m using(provider_key,external_market_id)
  order by c.market_name,c.external_market_id limit 250
 ) e;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc),'[]'::jsonb) into v_events from (
  select f.home_team_name,f.away_team_name,e.event_type,e.minute,e.extra_minute,e.team_name,e.player_name,e.detail,e.created_at
  from app_private.yarnhub_football_fixture_events e join app_private.yarnhub_football_fixtures f on f.id=e.fixture_id
  order by e.created_at desc limit least(p_limit,50)
 ) e;
 return jsonb_build_object('summary',v_summary,'quotes',v_quotes,'events',v_events,'market_catalogue',v_catalogue);
end;$function$;
revoke all on function public.yarnhub_owner_football_ingest_market_catalog(jsonb) from public,anon;
revoke all on function public.yarnhub_owner_football_set_market_mapping(bigint,text,jsonb,boolean,text) from public,anon;
revoke all on function public.yarnhub_owner_football_provider_feed(integer) from public,anon;
grant execute on function public.yarnhub_owner_football_ingest_market_catalog(jsonb),public.yarnhub_owner_football_set_market_mapping(bigint,text,jsonb,boolean,text),public.yarnhub_owner_football_provider_feed(integer) to authenticated;