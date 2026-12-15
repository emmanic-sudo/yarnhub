# YarnHub Profile Rebuild — Phase 12 Release Checklist

This checklist separates automated/static verification from checks that require a real browser session and member accounts. A GitHub commit or Supabase migration is not proof that Cloudflare has deployed the corresponding website files.

## Automated checks completed

- [x] Core profile, Personal Info, Site Info, customiser, Preview Studio, guestbook, privacy settings, and cosmetics admin JavaScript parsed successfully.
- [x] Each audited profile HTML page references JavaScript files present in the repository.
- [x] Each audited profile HTML page references the shared stylesheet.
- [x] Admin console DOM selectors match elements in its HTML.
- [x] Admin console is gated by `yarnhub_is_profile_cosmetics_admin()`.
- [x] Anonymous execution is denied for the admin access-check and cosmetic award RPCs.
- [x] Individual award, bulk award, and revoke RPCs check administrator status and require a reason.
- [x] Customization storage bucket is private, limited to 5 MiB, and allows only JPEG, PNG, WebP, and GIF.
- [x] Profile customization and cosmetic tables have RLS enabled.
- [x] Saved-design limit trigger exists exactly once.
- [x] No member currently exceeds five saved designs.
- [x] No active customization state points to a missing or another member's design.
- [x] Four frames and five effects are published in the catalogue.
- [x] Artwork upload Edge Function is ACTIVE at version 2; its GitHub source now matches the deployed source byte-for-byte.
- [x] Profile design asset Edge Function is ACTIVE at version 3.

## Manual browser acceptance tests — still required

Use dedicated test accounts. Do not use real member accounts or issue real awards during QA.

### Member access and profile pages
- [ ] Signed-out visitor is redirected or prompted to sign in.
- [ ] Basic Profile, Personal Info, and Site Info navigation works on desktop and mobile.
- [ ] Owner-only edit controls are hidden from visitors.
- [ ] Public, members-only, friends-only, and private fields obey their configured visibility.
- [ ] Blocking in either direction prevents restricted profile interactions and private guestbook access.
- [ ] Presence, rank, badges, wallet cards, friends, followers, timeline, and guestbook spotlight render from real data.

### Premium customisation
- [ ] Non-Premium member cannot open or save customisation changes.
- [ ] Active Premium member can save up to five private designs, but cannot create a sixth.
- [ ] Preset backgrounds, personal background uploads, and cover uploads preview and persist correctly.
- [ ] Invalid file types, oversized files, malformed images, and oversized dimensions are rejected.
- [ ] A saved design remains private to its owner.
- [ ] Applying a different design asks for confirmation and creates a recovery backup.
- [ ] Applying the already-active design does not create a duplicate backup.
- [ ] Manual reset asks for confirmation and creates a backup; resetting an already-default profile is idempotent.
- [ ] Recovery restore asks for confirmation, restores the correct appearance, and backs up the current appearance first.
- [ ] The five-design limit remains enforced when restoring a deleted design.
- [ ] Premium expiry preserves saved designs, uploaded artwork, and recovery backups while preventing new activation/customisation.

### Frames and effects
- [ ] Starter cosmetics and admin-awarded cosmetics display correctly.
- [ ] A member cannot activate a cosmetic they do not own.
- [ ] Revoked ownership prevents future activation.
- [ ] Five-effect maximum, one-effect-per-category rule, and compatibility rules are enforced by both UI and database.
- [ ] Premium Name Styling never changes or replaces the official rank badge.
- [ ] Reduced-motion preferences disable decorative animation.
- [ ] Cosmetic grant/revoke notifications appear only for the recipient and can be marked read.

### Admin console
- [ ] Non-admin signed-in member is denied access.
- [ ] Admin can search and select members.
- [ ] Individual grant records ownership, notification, actor, and reason.
- [ ] Bulk grant reports per-member successes and failures without hiding failed records.
- [ ] Revoke requires a reason and records history and notification.
- [ ] Ownership view reflects grants and revocations.
- [ ] History filters and catalogue publication changes work.
- [ ] Admin actions are confirmed before submission.

### Responsive and regression checks
- [ ] Test at narrow mobile width, tablet width, and desktop width.
- [ ] Profile portrait remains rectangular, correctly sized, and not cropped.
- [ ] Long usernames, empty states, slow network, and failed RPC/upload responses remain usable.
- [ ] Existing friend/follow, private messaging, profile reactions, guestbook, and settings flows still work.

## Release blockers / environment checks

- [ ] Run the manual browser acceptance tests above with a real Premium test account and a separate non-Premium account.
- [ ] Confirm the Cloudflare Worker/Pages deployment serves the latest GitHub commit. The current environment did not provide a working way to fetch the Worker URL or deploy to Cloudflare.
- [ ] Confirm Supabase Auth leaked-password protection is enabled in the project Auth settings. The Supabase security advisor currently reports it disabled.
- [ ] Review the remaining project-wide Supabase security/performance warnings. Some SECURITY DEFINER warnings are expected for authenticated RPCs and must be reviewed individually; do not bulk-revoke permissions without checking each function's purpose and guard.

## Current release assessment

**Code/database static checks: passed.**  
**Live browser acceptance: pending.**  
**Cloudflare deployment verification: pending.**  
**Production release: not yet certified.**
