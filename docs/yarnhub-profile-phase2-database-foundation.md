# YarnHub Profile Rebuild — Phase 2 Database Foundation

**Status:** Applied to Supabase production project on 2026-12-15.  
**Scope:** Additive database foundation. Existing member records were preserved.

## Applied Supabase migrations

| Version | Migration |
|---|---|
| 20261215142256 | yarnhub_profile_foundation_phase2_part1 |
| 20261215142321 | yarnhub_profile_foundation_phase2_part2 |
| 20261215142401 | yarnhub_profile_foundation_phase2_part3 |
| 20261215142441 | yarnhub_profile_foundation_phase2_part4 |
| 20261215142525 | yarnhub_profile_foundation_phase2_part5 |
| 20261215142534 | yarnhub_profile_foundation_phase2_part6 |
| 20261215142638 | yarnhub_profile_foundation_phase2_part7 |
| 20261215142802 | yarnhub_profile_phase3_member_status_rpc |
| 20261215142948 | yarnhub_profile_phase3_messaging_permission_rpc |
| 20261215143050 | yarnhub_profile_phase4_public_friend_list_rpc |
| 20261215143206 | yarnhub_profile_phase4_public_member_cards_rpc |

The Supabase project's migration history is the applied migration record. This document is a manifest and implementation summary, not a substitute for the SQL migration source.

## Relationship foundation

- `public.member_follows`: public one-way follows for signed-in members, with self-follow and duplicate prevention.
- Existing `public.friend_requests` remains the source of accepted mutual friendships. Its existing trigger continues to enforce recipient-only acceptance and now rejects requests across a block.
- Blocking removes follow edges in both directions. Blocked pairs are excluded from relationship summaries and messaging permissions.
- New conversation creation and message insertion require an accepted friendship or a follow from sender to recipient. The recipient's existing friends-only preference remains a stricter restriction.

## Profile access and privacy

- Profile, guestbook and guestbook-reply table reads are now restricted to authenticated members.
- Profile visitor identities are readable only by the profile owner.
- `public.yarnhub_get_profile_view_count(text)` exposes an aggregate count to authenticated members without exposing visitor identities.
- `public.yarnhub_get_member_profile(text)` now returns privacy-filtered details and relationship counts/status, while excluding blocked relationships.

## Customisation and recovery

- `profile_customization_designs`: private saved designs, maximum five per member. A transaction-level advisory lock protects the limit against concurrent saves.
- `profile_customization_state`: active design pointer; members can read it, but activation is performed only through the audited RPC.
- `profile_customization_recovery`: private snapshots created on every activation and restoration.
- `profile_customization_assets`: metadata for owner-uploaded assets.
- Private Storage bucket: `yarnhub-profile-customization`, 5 MB per object, JPEG/PNG/WebP/GIF. Upload, update and delete require active CL Premium or an authorised admin. Object paths are scoped to the uploader's user ID.
- Saved designs and assets are retained when Premium expires; edits and activation are gated by active Premium.

RPCs:
- `public.yarnhub_activate_profile_design(uuid)`
- `public.yarnhub_restore_profile_design(uuid)`

## Frames, effects and administration

- `profile_frame_catalog`, `member_profile_frame_ownership`
- `profile_effect_catalog`, `member_profile_effect_ownership`
- `profile_effect_compatibility`
- `profile_cosmetic_award_history` — immutable audit history.
- `profile_cosmetic_notifications` — private grant/revocation notifications.
- Archived cosmetics remain visible to existing owners; new grants are limited to published collectible/exclusive items.
- Member ownership is read-only through the client API. Admin grant/revoke operations are performed through audited RPCs with mandatory reasons. Bulk frame/effect grants return per-recipient results.

RPCs:
- `public.yarnhub_admin_award_profile_cosmetic(uuid,text,uuid,text)`
- `public.yarnhub_admin_bulk_award_profile_cosmetic(uuid[],text,uuid,text)`
- `public.yarnhub_admin_revoke_profile_cosmetic(uuid,text,uuid,text)`

## YarnHub Status Levels

The existing live rank lookup was renamed to the approved ten regular rank names without changing level numbers, member progress rows, rank history, active-time thresholds, points requirements or contribution requirements:

1. Newbie
2. Explorer
3. Regular
4. Rising Star
5. Elite
6. Champion
7. Legend
8. Overlord
9. Sovereign
10. Unstoppable

A separate `yarnhub_special_status_awards` system reserves **Immortal** for admin-only awards. Its history is immutable and members receive grant/revocation notifications. Official badge asset tables are in place; actual artwork paths remain empty until assets are supplied.

RPC:
- `public.yarnhub_admin_set_immortal(uuid,text,text)`

**Not yet changed:** Rank thresholds, the existing points/contribution gates, and the online-time accumulation/reset model. Those rules remain pending an agreed eligible-time window and thresholds. Existing rank progress and reward history were preserved.

## Security and verification

- RLS is enabled on every new public table.
- Default broad grants were revoked from `anon` and `authenticated`; each table has explicit role grants.
- Private drafts, recovery records, ownership records and award history have owner/admin-scoped access.
- Public/anonymous execution was revoked from the new security-definer RPCs.
- Design-limit test (five accepted, sixth rejected) passed; test rows were removed.
- Follow-based messaging permission test passed.
- Blocking test confirmed both follow directions are removed.
- Profile RPC test passed.
- Verification confirmed 9 existing rank-progress rows and 2 rank-history rows remained intact; no test designs, follow records, frame/effect records or Immortal awards were left behind.
- Supabase security advisors showed no findings matching the new profile foundation. Existing unrelated project advisories remain and were not broadly altered in this phase.

## Next phase

Phase 3 — Profile Core: implement the new profile header, relationship controls, profile overview, rank/badge display, and safe rendering of active Premium customisation.
