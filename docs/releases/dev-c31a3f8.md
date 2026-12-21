# Scrobr dev-c31a3f8 — Watch history and episode spoilers

Open history for a single show, season or list and catch up on episodes without marking the rest of a season watched.

## What's new

- **Watch history** on a show, season or list keeps searches within that selection on supported servers.
- **Mark watched through this episode** asks for confirmation and logs unwatched episodes with confirmed air dates through today, up to the episode you selected.
- **Spoiler protection** in Settings lets you hide episode titles, overviews, images, ratings, runtime and comments until you watch. You can reveal details temporarily on the episode page.
- **One-click watched** logs a first play immediately. Turn it off to review plays or pick a watch time. You can also log rewatches and confirm before removing all plays.
- **Calendar** labels shows that Scrob identifies as coming from your watchlist.

## Test / verification

Compare a show’s history with one season. Try hiding and revealing an unwatched episode’s title. Check the season and episode number before confirming a watch-through.

## Notes

- Scoped history requires Scrob 2.41 or later. Servers without the one-click preference keep the original direct watch controls.
- Watch-through skips specials and episodes without confirmed dates. It checks the season again on retry and writes one episode at a time, which can take longer for large seasons.
- Spoiler settings cover in-app displays. Android system notifications are unchanged. Automatic list cleanup and recovery remain in the web UI.
- Android versionCode 11309 matches the previous numbered build. You may need to install the APK manually.

**Full Changelog**: https://github.com/driftywinds/scrobr/compare/v1.13.9...dev-c31a3f8
