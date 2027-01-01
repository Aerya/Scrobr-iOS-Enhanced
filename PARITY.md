# Scrobr parity

The app is a native Flutter client over `/api/proxy`; it does not embed the web
UI or bundle any server address. The user supplies and verifies their own Scrob
server on first launch. Development baseline **Scrob 2.40.0**. The
[2.43.2 impact review](docs/audits/2026-12-21-scrob-2.43.2.md) covers Scrobr 1.13.7
by source inspection.

On iOS, account changes also clear local release reminders and the shared calendar widget snapshot. Notification preferences are retained.

## Optional direct integration

Settings > SeerrNG connects each Scrob profile to a personal HTTPS session. Movie and TV details support watchlist changes, availability and requests with season selection. Disconnecting restores the default Scrob request provider, including SeerrCatalog.

## Native screens

| Web area | Android |
| --- | --- |
| `/login`, `/register`, `/forgot-password` | First-run server URL verification, password login with localized show/hide controls and visible checkbox feedback, TOTP/backup-code challenge, registration, reset email; `AutofillGroup` hints |
| `/` dashboard | Swipeable Shows/Movies Home with cached rows kept on a failed refresh, Next Up with optimistic next-episode advancement, watch queue (permanent rejections dropped one at a time with a single notice), per-tab sorting, custom shortcuts, optional Dashboard with synced section order and visibility and Next Up hero actions |
| `/discover`, `/movies`, `/shows` | Progressive Discover rows with cached first pages and native Explore with Popular/Top Rated/Trending plus per-page grid/list preferences, genre, year, rating, watch, list and my-rating filters |
| `/search` | Movies, shows, people |
| `/trending/movies`, `/trending/shows` | Native browse pages. Every infinite list keeps its loaded rows when a later page fails and ends with one compact "Couldn't load more" row with Retry; scrolling never retries by itself |
| Grouped episodes | Screen reader actions to expand and collapse history groups |
| Media cards | Screen reader support for navigation, selection, ratings, watched status and available actions. Mark watched has a 48 × 48 logical pixel tap target. |
| `/history`, `/continue-watching` | Native with filters, manual scrobble, delete (single and bulk with confirmation), bulk change date on Scrob 2.45+, session clear |
| `/next-up` | Native, hidden Next Up toggle and synced grid/list preference |
| `/calendar` | Native day range, provider-specific episode reminders, Unicode title matching |
| `/lists`, `/list/{id}` | Native CRUD, add/remove toggle, reorder, privacy, per-list sorting; edits bump the list revision other screens refresh on |
| `/profile`, `/profile/{id}` | Native stats, follow, avatar upload/removal, top-rated/recent “see all”, language/genre profile fields |
| `/stats` | Native watch time, activity, ratings, weekdays, genres |
| `/progress`, `/dropped` | Native |
| movie/episode/show/season/person/network/studio/collection pages | Native detail, cast (including series and season pages), recommendations, comments, Trakt comments, ratings, watch state, lists, requests |
| `/settings`, `/user-settings` | Preferences including 24-hour time in History and watch sync, API key, password/email/2FA, connected apps with revocation retry, native ZIP export/import, font with weight/roundness/optical-size sliders, preview and reset, and IANA time-zone override |
| `/connections` | Native list/sync/push/toggles/schedules/library selection; **linking is web-only by requirement** |
| `/admin` | Native settings, users (create/reset/disable 2FA/delete), requests, cache, metadata heal, database backup/restore |
| `/about` | Native About with server/version/source links |

## Scrob 2.41.0 through 2.43.2

| Area | Native support on main | Web controls and Android limitations |
| --- | --- | --- |
| First account | Registration prompts for the setup token only when requested | Web setup remains available |
| Calendar | Watchlisted shows can appear alongside followed titles and feed reminders | From watchlist appears when the server supplies the source flag |
| Lists | Refresh to see changes from automatic cleanup | Configure cleanup, include earlier watches or restore removals within seven days |
| History | General history, individual episodes, whole seasons and scoped history for shows, seasons and lists on 2.41+ | Scoped history requires server support |
| Mark watched through an episode | Confirms the cutoff and uses individual episode writes, including on older servers | Regular seasons only. Episodes without confirmed air dates are skipped |
| Explore and Home | Dropped-title filters, section order and visibility, Next Up actions and grid/list preferences | Requires account settings from Scrob 2.41+ |
| Movie and episode plays | One-click watched preference, play dates, rewatches and custom timestamps | Servers without this preference retain direct watch toggles |
| Collection | Adding a movie or show opens a "Collected on" sheet with "Today" (no `collected_at`; the server uses now) and "Pick a date"; a picked day is sent as local noon expressed in UTC on `POST /media/collect` and `/media/collect-show`, and picking today behaves like Today. Dismissing the sheet or cancelling the picker sends nothing | Removing from the library sends no date |
| Spoilers | Configure unwatched episode titles, summaries, stills, ratings, runtime and comments in Settings. Reveal on the episode page. | The controls appear when the account exposes spoiler preferences. Android system notifications remain separate. |
| Connections | Device approvals, Silo connections on Scrob 2.45+ (library selection, skipping unmatched titles) and optional skipping of unmatched titles on Plex, Jellyfin, Emby and Silo | Link new connections |

## Deliberate exclusions (per product direction)

- OIDC/SSO and OIDC identities.
- In-app video playback.
- Provider/account linking (including Silo): opens the web UI; the app manages
  existing connections only.
- External rating sources (IMDb, Rotten Tomatoes, Metacritic, Letterboxd,
  Trakt): the app shows TMDB and your own ratings only.
- TVDB-only titles without a TMDB id open the matching web detail page.
- Public poster wall and anonymous browsing are not exposed natively because
  the app requires a session.

## Image authentication

`/media/image/...` requires a JWT (Authorization header, `?token=`, or the
`token` cookie) even though posters contain no private data. An API key is not
accepted. The app sends `Authorization` on all own-proxy image requests, but
media-image URLs only carry the public proxy gate key as `X-Api-Key`, never
the real API key. Dart strips `Authorization` on cross-origin redirects to
TMDB/TVDB, so the session cannot leak (the gate key is not a secret). Poster
widgets also fall back to the public TMDB/TVDB URL if the proxy fails.

## Data

- Native export: `GET /export/data` ZIP, shared via Android. The temporary
  copy in the app's temp folder is removed when sharing fails or is replaced
  by the next export or app start; the newest copy is kept for the share
  target that may still be reading it. Only `scrob-export-*.zip` and
  `scrob_backup_*.bak` copies are ever deleted.
- Export needs a password session: the proxy's `/api/proxy/export/data`
  checks the session token only, so an API key never reaches the route. The
  export tile lives in the Account section, which API-key sessions do not see;
  the API-key card says data export needs a password login, and the export
  guard in the settings screen refuses an API-key session before any request
  is sent. A 401 never signs the user out.
- Native import: `.zip` picker → `POST /export/import`.
- On 2.43.2, new Scrob exports include dropped shows and movies. Android
  requests watched-data import, which also restores those entries when present.
- Native admin backup/restore: `.bak` file.
- Scheduled backups: `scrobr-backup-<host>-<address hash>-<date>.bak` written
  through a verified temporary name; pruning keeps the newest backups of the
  same server only (matching host and full address hash) and never deletes a
  file whose server the name does not tell.

## Notifications

- Calendar-release notifications are native. Tapping one opens the released
  movie or episode page, from a cold start and while the app is running.
  **Snooze 1h** re-posts the same notification an hour later with its own
  title, text and media ids. **Mark watched** is sent through `POST /history`
  with the tap time as `watched_at`; when the server cannot be reached the
  mark is retried later by WorkManager for the same account only.

## Signing / release

Development tags use `dev-<commit>` for both APKs and bundles. All variants share
a commit-based versionCode. Stable builds reserve the next code on the same commit.

See `README.md` and `.skills/release-apk/SKILL.md`. CI decodes
`ANDROID_KEYSTORE_BASE64` into `android/app/release.keystore`, writes the ignored
`android/key.properties`, and falls back to debug signing when the secret is
absent.

The iOS release feed lives on `main`. A moving compatibility tag keeps the legacy AltStore URL available without a second branch.
