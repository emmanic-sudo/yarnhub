create or replace function public.yarnhub_owner_football_set_market_mapping(
 p_external_market_id bigint,p_market_code text,p_selection_aliases jsonb,p_approved boolean,p_reason text
) returns jsonb language plpgsql security definer set search_path=''
as $function$
declare v_status text;v_alias_count integer;v_aliases jsonb;
begin
 if auth.uid() is null or not app_private.yarnhub_is_platform_owner() then raise exception 'Permanent Owner access required' using errcode='insufficient_privilege'; end if;
 if p_external_market_id is null or length(btrim(coalesce(p_reason,'')))<3 then raise exception 'Provider market and a clear reason are required'; end if;
 if not exists(select 1 from app_private.yarnhub_football_provider_market_catalog where provider_key='sportmonks' and external_market_id=p_external_market_id) then raise exception 'Refresh the provider market catalogue before mapping'; end if;
 if not exists(select 1 from app_private.yarnhub_football_market_catalog where market_code=p_market_code) then raise exception 'Unknown YarnHub market code'; end if;
 if jsonb_typeof(p_selection_aliases)<>'object' then raise exception 'Selection aliases must be a JSON object'; end if;
 select count(*) into v_alias_count from jsonb_each_text(p_selection_aliases);
 if v_alias_count<1 or v_alias_count>100 then raise exception 'Add between 1 and 100 explicit selection aliases'; end if;
 if exists(select 1 from jsonb_each_text(p_selection_aliases) e where length(regexp_replace(lower(btrim(e.key)),'[^a-z0-9]+','','g'))=0 or length(btrim(e.value))=0 or length(btrim(e.value))>80) then raise exception 'Selection alias keys and values must be valid non-empty text'; end if;
 select jsonb_object_agg(regexp_replace(lower(btrim(e.key)),'[^a-z0-9]+','','g'),btrim(e.value)) into v_aliases
 from jsonb_each_text(p_selection_aliases) e;
 if (select count(*) from jsonb_object_keys(v_aliases))<>v_alias_count then raise exception 'Two aliases normalize to the same key; remove the duplicate'; end if;
 v_status:=case when p_approved then 'approved' else 'candidate' end;
 insert into app_private.yarnhub_football_provider_market_mappings(provider_key,external_market_id,yarnhub_market_code,selection_aliases,mapping_status,admin_reason,updated_by,updated_at)
 values('sportmonks',p_external_market_id,p_market_code,v_aliases,v_status,btrim(p_reason),auth.uid(),now())
 on conflict(provider_key,external_market_id) do update set yarnhub_market_code=excluded.yarnhub_market_code,
 selection_aliases=excluded.selection_aliases,mapping_status=excluded.mapping_status,admin_reason=excluded.admin_reason,
 updated_by=excluded.updated_by,updated_at=now();
 insert into app_private.yarnhub_football_provider_mapping_audit(provider_key,external_market_id,yarnhub_market_code,mapping_status,selection_aliases,reason,changed_by)
 values('sportmonks',p_external_market_id,p_market_code,v_status,v_aliases,btrim(p_reason),auth.uid());
 return jsonb_build_object('success',true,'external_market_id',p_external_market_id,'market_code',p_market_code,'status',v_status,'normalized_aliases',v_aliases);
end;$function$;