# YarnHub

**Africa connects here.**

YarnHub is a lightweight, mobile-first African community website built with original YarnHub branding.

## Current project foundation

- Username-based registration and login through Supabase Auth.
- Member dashboard with private inbox and friend requests.
- Separate Credits and Gold Coins wallets.
- 30-minute reward claims: 200 Credits (+3 daily points) and 3 Gold Coins (+2 daily points).
- Separate wallet transaction histories.
- Member of the Day leaderboard with daily Top 10 rewards and scheduled UTC settlement.
- Forum foundation with eight categories, public/private topics, replies, likes, bookmarks, follows, reports and moderation-role support.

## Services

- Static frontend files are served through the YarnHub Cloudflare Worker.
- Supabase project: YarnHub (separate from the Banj Emmanuel website).
- Supabase Edge Function: `bonus-credit` (JWT verified).

## Important implementation notes

- The current forum first release supports topic images through image URLs; direct file uploads, a full notification centre, moderator assignment UI and complete moderation tools are still to be added.
- The current forum feed lists the newest topics; a combined last-20 activity feed (topics and replies) is still to be completed.
- The rank/reputation system and seasonal leaderboards are planned but not yet implemented. Exact rank thresholds remain subject to final approval.
- The daily Member of the Day payout job is scheduled for 00:05 UTC and awards the approved Top 10 prize table.
- Changes committed to GitHub may need a fresh deployment from the Cloudflare Workers & Pages dashboard before they appear on the live site.

## Local preview

Open `index.html` in a browser. The frontend uses Supabase directly for supported member features.

Keep the existing Banj Emmanuel website repository and backend separate from YarnHub.
