-- Align saved-design validation with uploaded-background support.
-- Personal backgrounds intentionally store background_preset as JSON null.
create or replace function app_private.yarnhub_validate_profile_design_config()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
 v_id text;
 v_background_preset text;
 v_background_asset_id text;
begin
 if coalesce(new.design_config->>'layout','classic') not in ('classic','compact','expanded') then raise exception 'Invalid profile layout.'; end if;
 if new.design_config ? 'accent_color' and (new.design_config->>'accent_color') !~ '^#[0-9A-Fa-f]{6}$' then raise exception 'Invalid accent colour.'; end if;

 v_background_preset := nullif(new.design_config->>'background_preset','');
 v_background_asset_id := nullif(new.design_config->>'background_asset_id','');
 if v_background_preset is not null and v_background_preset not in ('emerald','royal_gold','forest','midnight') then
   raise exception 'Invalid background preset.';
 end if;
 if v_background_preset is null and v_background_asset_id is null then
   raise exception 'Choose a background preset or upload a personal background.';
 end if;

 if new.design_config ? 'cover_position' and coalesce(new.design_config->>'cover_position','') not in ('center','top','bottom') then raise exception 'Invalid cover position.'; end if;
 foreach v_id in array array[
  nullif(new.design_config->>'frame_id',''),
  v_background_asset_id,
  nullif(new.design_config->>'cover_asset_id','')
 ] loop
  if v_id is not null then perform v_id::uuid; end if;
 end loop;
 if new.design_config ? 'effect_ids' then
  if jsonb_typeof(new.design_config->'effect_ids')<>'array' then raise exception 'Effect selections must be a list.'; end if;
  if jsonb_array_length(new.design_config->'effect_ids')>5 then raise exception 'A maximum of five effects can be selected.'; end if;
  for v_id in select value from jsonb_array_elements_text(new.design_config->'effect_ids') loop
   perform v_id::uuid;
  end loop;
 end if;
 return new;
end;
$function$;
