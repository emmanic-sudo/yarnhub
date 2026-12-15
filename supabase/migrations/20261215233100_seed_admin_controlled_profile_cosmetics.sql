-- YarnHub Phase 10: approved premium profile frame and effect catalogue.
-- Cosmetics are published for discovery but require admin-granted ownership.
-- No credits, achievements, or automatic unlocks are applied.

insert into public.profile_frame_catalog
  (frame_name,category,description,is_animated,premium_only,publication_status,metadata)
values
  ('Emerald Elite','exclusive','Deep emerald portrait frame with a refined gold double edge.',false,true,'published',
   '{"visual_style":"emerald_elite","motion":"static","access":"admin_grant"}'::jsonb),
  ('Royal Gold','exclusive','Royal gold portrait frame with a layered metallic edge.',false,true,'published',
   '{"visual_style":"royal_gold","motion":"static","access":"admin_grant"}'::jsonb),
  ('Neon Aura','exclusive','Cyan and violet neon portrait frame with a soft glow.',false,true,'published',
   '{"visual_style":"neon_aura","motion":"static","access":"admin_grant"}'::jsonb),
  ('Crimson Royal','exclusive','Crimson and gold royal portrait frame.',false,true,'published',
   '{"visual_style":"crimson_royal","motion":"static","access":"admin_grant"}'::jsonb)
on conflict (frame_name) do update set
  category=excluded.category,description=excluded.description,is_animated=excluded.is_animated,
  premium_only=excluded.premium_only,publication_status=excluded.publication_status,metadata=excluded.metadata,
  updated_at=now();

insert into public.profile_effect_catalog
  (effect_name,category,description,is_animated,premium_only,publication_status,award_class,metadata)
values
  ('Avatar Glow','avatar_glow','A subtle accent-colour glow around the member portrait.',false,true,'published','exclusive',
   '{"visual_style":"avatar_glow","reduced_motion":"static","access":"admin_grant"}'::jsonb),
  ('Animated Border','animated_border','A lightweight animated colour edge around the member portrait.',true,true,'published','exclusive',
   '{"visual_style":"animated_border","reduced_motion":"static_gold_border","access":"admin_grant"}'::jsonb),
  ('Golden Particles','golden_particles','Small decorative gold sparkles around the member portrait.',false,true,'published','exclusive',
   '{"visual_style":"golden_particles","reduced_motion":"static","access":"admin_grant"}'::jsonb),
  ('Premium Name Styling','name_effect','A premium glow treatment for the display name.',false,true,'published','exclusive',
   '{"visual_style":"name_effect","reduced_motion":"static","access":"admin_grant"}'::jsonb),
  ('CL Premium Crown','premium_crown','A decorative crown above the member portrait; it never replaces the official rank badge.',false,true,'published','exclusive',
   '{"visual_style":"premium_crown","reduced_motion":"static","rank_badge_protected":true,"access":"admin_grant"}'::jsonb)
on conflict (effect_name) do update set
  category=excluded.category,description=excluded.description,is_animated=excluded.is_animated,
  premium_only=excluded.premium_only,publication_status=excluded.publication_status,
  award_class=excluded.award_class,metadata=excluded.metadata,updated_at=now();

insert into public.profile_effect_compatibility(effect_id,compatible_effect_id,is_compatible,updated_at)
select a.id,b.id,true,now()
from public.profile_effect_catalog a
join public.profile_effect_catalog b on a.id < b.id and a.category <> b.category
where a.effect_name in ('Avatar Glow','Animated Border','Golden Particles','Premium Name Styling','CL Premium Crown')
  and b.effect_name in ('Avatar Glow','Animated Border','Golden Particles','Premium Name Styling','CL Premium Crown')
on conflict (effect_id,compatible_effect_id) do update
set is_compatible=excluded.is_compatible,updated_at=now();
