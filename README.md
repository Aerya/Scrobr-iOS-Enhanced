<h1>
  <img src="assets/scrobr-app-dark.svg" width="56" alt="Scrobr logo" align="middle">
  Scrobr
</h1>

Scrobr is a native Flutter client for [Scrob](https://github.com/ellite/scrob) — the
self-hosted media tracker (Letterboxd + Trakt for your own library).

The app talks to the Scrob backend through the same `/api/proxy` surface the
PWA uses. It supports JWT username/password sessions, optional API-key sessions,
and the main browsing, tracking, social and settings flows of the web UI.

**Server compatibility.** Scrobr was developed against Scrob 2.40.0. A
[source review through Scrob 2.43.2](docs/audits/2026-12-21-scrob-2.43.2.md)
found no required app update for existing accounts. Upstream advises skipping
[2.43.1](https://github.com/ellite/scrob/releases/tag/v2.43.1) due to a startup issue.

When a new server requests a setup token for its first administrator, enter
the token from the server log in **Create an account**. Older servers and
subsequent registrations keep the standard form.

[Privacy policy](PRIVACY.md) · [GNU AGPL v3](LICENSE)

[![Downloads](https://img.shields.io/github/downloads/driftywinds/scrobr/total?style=for-the-badge&cacheSeconds=3600)](https://github.com/driftywinds/scrobr/releases) [![Latest Release Downloads](https://img.shields.io/github/downloads/driftywinds/scrobr/latest/total?style=for-the-badge&cacheSeconds=3600)](https://github.com/driftywinds/scrobr/releases/latest)

[<img src="https://raw.githubusercontent.com/driftywinds/driftywinds/refs/heads/main/Images/custom_badge_obtainium.png"
    alt="Get it on Obtanium"
    height="75">](https://apps.obtainium.imranr.dev/redirect?r=obtainium://add/https://github.com/driftywinds/scrobr) [<img src="assets/google-play-badge.png"
    alt="Get it on Google Play"
    height="75">](https://play.google.com/store/apps/details?id=com.dw.scrobr)

## Install

Download Scrobr from GitHub Releases, as a universal APK or per-ABI APKs:
[github.com/driftywinds/scrobr/releases](https://github.com/driftywinds/scrobr/releases).
It is also available on [Google Play](https://play.google.com/store/apps/details?id=com.dw.scrobr).

### Development builds

GitHub pre-releases named `dev-<commit>` identify the exact code being tested.
To follow them in Obtainium, enable **Include prereleases** for the GitHub
source and use date sorting. Choose **Use release date as version** if the
commit tags or a switch back to a lower numbered release confuse version
detection. Leave prereleases off for stable updates only.

All APKs and the bundle share an Android versionCode. New commits on main
advance it, and a stable build also upgrades a dev build of the same commit.
Rebuilding the same tag keeps the code unchanged. Automatic installation
also depends on your Android permissions and Obtainium settings.

## Screenshots

| Home | Calendar |
| --- | --- |
| <img src="play-store/01-home.jpg" width="300" alt="Scrobr home screen"> | <img src="play-store/02-calendar.jpg" width="300" alt="Scrobr release calendar"> |
| **Progress** | **Discover movies** |
| <img src="play-store/03-progress.jpg" width="300" alt="Scrobr show progress"> | <img src="play-store/04-discover-movies.jpg" width="300" alt="Scrobr discover movies"> |
| **Discover shows** | **History** |
| <img src="play-store/05-discover-shows.jpg" width="300" alt="Scrobr discover shows"> | <img src="play-store/06-history.jpg" width="300" alt="Scrobr watch history"> |
| **Profile** | **Settings** |
| <img src="play-store/07-profile.jpg" width="300" alt="Scrobr profile and stats"> | <img src="play-store/08-settings.jpg" width="300" alt="Scrobr settings and appearance"> |

## Features

- First launch asks for your own Scrob server URL and verifies it before saving.
  Password login with localized show/hide controls, TOTP/backup-code challenge, "stay logged in" with tap feedback, registration
  and API-key sign-in.
- On supported servers, open Home → More → Dashboard to see your web section
  layout. Use Home sections to reorder or hide rows. Discover opens on demand.
  The first Next Up episode offers watch, list and collection actions.
- Toggle grid or list view independently in Next Up, Explore Movies and
  Explore Shows on servers that expose view preferences.
- Home: swipeable Shows | Movies tabs, per-tab sorting (last watched, recently
  added, title, TMDB rating, my rating, year and random), and a customisable
  quick-shortcut row. A failed refresh keeps the rows (and cached list) that
  were already shown and shows a quiet note; a half-failed refresh applies the
  part that answered. Opening Home offline also keeps the cached rows and
  never overwrites them with an empty list. A genuinely empty answer still
  clears them.
- Optimistic watch actions from Home: mark several episodes without waiting for
  each server sync; the row advances to the next real episode and the queued
  marks flush after 5 seconds of inactivity. A sync icon shows pending, sending
  and last-batch state. A watch the server permanently rejects is dropped on
  its own with one notice while the rest of the queue is still sent; temporary
  failures keep the whole queue in order.
- Discover: trending, now playing / on air, upcoming / new episodes, top rated,
  for you, hidden gems and streaming rows for movies and shows. Rows load
  independently. Opening the other tab starts its requests on demand.
  See all reuses the first page for Trending and Top Rated for up to five minutes.
- Follow movies and shows into a private "Following · Calendar" list.
  Followed shows/movies are merged into the Calendar without being collected,
  and the calendar window can be set from 7 to 90 days.
  Reminders distinguish episodes with matching TMDB and TVDB numbers.
  A From watchlist label identifies shows added by the server watchlist.
  Titles without IDs retain accented and non-Latin letters when merged.
- Explore screen for movies/shows: popular, top rated and trending categories
  with genre, year, rating, watch-state and list filters. Accounts with Scrob
  2.41 view preferences can also include only dropped titles or exclude them.
- Optional Library tab (off by default; enable in Settings) for movies and shows
  with sort, watched/rating/list/year/genre filters, saved presets and infinite
  scrolling. Pull-to-refresh fetches fresh data and updates the short-lived
  cache; simply opening the tab still uses the cache.
- Infinite lists (Library, Explore, Browse, search, profile media, studios,
  history and person credits) keep the rows that already loaded when a later
  page fails and end with one compact "Couldn't load more" row with Retry;
  scrolling never retries by itself. First-page errors keep their full error
  view.
- Search across TMDB movies, shows and people, plus Scrob user search. Voice
  search hands your speech to the device's speech-recognition service, and QR
  sign-in uses the camera to read a server QR code.
- Movie, show, season, episode, person, collection and studio/company pages
  with cast, crew, recommendations, release dates and where-to-watch.
- Trending trailer row on Discover.
- Optional Discover → Shows row of airing Korean, Chinese and Japanese dramas
  from TVmaze (off by default), and exact TVmaze episode air times for
  calendar-release notifications (exact times are on by default, but only used
  while Calendar releases is enabled).
- Screen readers can expand and collapse grouped episodes in watch history.
- On servers offering spoiler protection, choose which unwatched episode
  details to hide in Settings. Reveal them temporarily on the episode page.
- Screen readers can open or select media cards, hear ratings and watched
  status, and use the available long-press and Mark watched actions.
- The Mark watched shortcut on posters has a 48 × 48 logical pixel tap target.
- Actions: mark watched/unwatched (item, season or show; season actions use the
  episode order currently shown). Undoing an unwatch puts every removed play
  back at its original date (plays without a known date stay undated); Undo is
  only offered when the plays could be read first. 1–10 ratings,
  comments with spoilers, Trakt community comments (when enabled), add to list,
  collect/request, drop/undrop, rewatch, trailer launch and timed manual
  watching sessions.
- Request movies and TV shows from their detail pages when requests are
  enabled on the Scrob server; the page refreshes after a successful request.
- Watch history with date grouping, filters, per-entry delete and unwatch.
  History and list edits refresh the screens that depend on them (Home, Shelf,
  History), so the next visit shows the current state.
  Select several entries to delete them at once after a confirmation that
  states the count; they go in chunks of up to 1000, with an older server
  falling back to per-entry deletes. Entries that could not be deleted stay
  selected and the result reports both counts.
  In selection mode, **Change date** opens the usual date and time pickers
  and moves the selected entries to that time in one request per 1000 ids.
  Servers older than Scrob 2.45 do not have that endpoint: the app says so
  and changes nothing.
  On Scrob 2.41+, open Watch history from show and season menus or the
  history button on a list to search just that selection.
  From a regular episode, confirm **Mark watched through this episode** to
  log only unwatched episodes in that season with a confirmed air date up
  to today. Retrying checks the latest watch state before continuing.
- On servers with One-click watched, movie and episode pages let you review
  plays, log a rewatch or choose a date and time in the app's time zone.
  Turn on One-click watched to log a first play immediately.
- Lists (watchlist, private/friends/public), create/edit/delete, per-list
  sorting and add/remove toggles with membership checks. Pull-to-refresh
  bypasses the response cache and stores the fresh lists.
- Profiles with follow/unfollow, top rated and recently watched rows with
  paginated “see all” pages, stats charts (watch time, activity, ratings,
  weekdays, genres) and public profiles.
- Calendar, progress, dropped, existing connection management (toggles,
  schedules, push/sync controls) and About.
- In Connections, **Skip unmatched titles** leaves titles without a TMDB
  match out of sync when Plex, Jellyfin, Emby or Silo offers the option.
- Settings: preferences, API-key regeneration, password/email/2FA, connected
  apps with inline errors and retry for failed revocations, native ZIP data export/import, manage-on-web links for
  providers/integrations and an admin panel for settings, users, requests,
  maintenance and database backup/restore.
- Appearance: system or Allo font with weight, roundness and optical-size
  sliders, a live preview and a reset to the shipped look; gradient/solid
  accent colours; and a time zone override with the full IANA list. The
  default follows the phone zone.
- Release APK workflows: `v*` tags publish pre-release split + universal APKs
  through the all-ABI workflow; the universal-only workflow is manual.
- Privacy: no ads, analytics or crash reporting. Credentials are kept in
  Android's `EncryptedSharedPreferences`, not the plain preferences file.

## Run

```sh
flutter pub get
flutter run
```

On first launch the app asks for your own Scrob server URL, verifies it, and
then saves it. No server is bundled or assumed.

## Build

```sh
flutter build apk --release
```

Without the keystore secrets below, the build falls back to the debug key so
it is directly installable. Current release workflows refuse to publish a
debug-signed build.

See [PARITY.md](PARITY.md) for the web-to-native feature map and deliberate
exclusions.

## Engineering

- Artwork is disk-cached through `cached_network_image`. Proxy requests carry
  the session headers; a failed public TMDB or TVDB image falls back to the
  public URL without credentials, and API-key sessions load those directly.
- Bottom tabs are built lazily on first visit.
- API calls time out after 20 seconds; binary and multipart calls share the
  same 401 handling as normal requests.
- Home watch actions are optimistic and queued locally; the queue flushes after
  5 seconds of inactivity and survives a force-close.
- Timestamps are rendered in the phone time zone by default, or an optional
  IANA override, using the bundled `timezone` database. History and the watch
  sync sheet use the account’s 24-hour time setting, which defaults to off.
- CI runs the release-script checks, `flutter analyze --no-fatal-infos` and
  `flutter test`, plus the Android build and the Kotlin JVM unit tests under
  `android/app/src/test`, on pull requests and pushes to `main`
  (`.github/workflows/ci.yml`).
- Data exports (`scrob-export-*.zip`) and admin database backups
  (`scrob_backup_*.bak`) handed to Android's share sheet live in the app's
  temporary folder only briefly: a failed share deletes its copy, and copies
  left by earlier runs are deleted at the next export or app start. The newest
  copy is kept until then because Android does not say when the chosen target
  has finished reading it; no other file in the temporary folder is deleted.
- Calendar-release notifications are native (`android/app/src/main/kotlin`).
  Tapping one opens the released episode's or movie's page, including from a
  cold start; only the notification's numeric ids are used (never a URL or a
  route), and a signed-out app stays on the sign-in screen.
  **Mark watched** sends the mark straight away. When the server cannot be
  reached (no network, timeout, 5xx, 429, 404 or another non-final status) the
  mark is retried by a unique WorkManager job that waits for a network and
  backs off, sending the original tap time as `watched_at` (the Scrob
  `POST /history` field), up to 8 attempts in all; the job stores the account
  identity, never a credential, and is dropped instead of running for another
  account or after signing out. A 400, 401, 403 or 422 answer, the last failed
  attempt, or a release whose notification has no usable ids, posts a short
  "Not marked watched" notification instead of retrying (test notifications
  stay quiet). A 409 answer means the play is already recorded and counts as
  done.
- Backup files are written to a temporary `...bak.part` name, checked against the
  downloaded byte count and the stream's close, and only then renamed to
  `scrobr-backup-<server>-<hash>-<date>.bak`, where `<server>` is the
  lowercased host (with `-p<port>` for an unusual port) and `<hash>` is the
  first 8 hex digits of SHA-256 over the normalised server address, so two
  servers that share a host prefix or a host with different paths never share
  a name. A failed or interrupted write deletes only its temporary file. If
  the folder's document provider cannot rename, the backup is copied under
  the final name, the copy is length-checked and the temporary file is
  deleted. Old backups are pruned only after a successful backup and only for
  that full server tag; files named by older versions
  (`scrobr-backup-<date>.bak`), another server's, another app's or anything
  else in the folder are never deleted.
  TVmaze is contacted only while the experimental Asian-drama row is on (off by
  default) or while exact episode air times are on (on by default) together
  with Calendar releases (off by default); the
  [privacy policy](PRIVACY.md) lists what is sent.

## Release workflow

Pushing a `v*` tag runs `.github/workflows/release-all-abis.yml`. It builds four
APKs and publishes them as a **pre-release**:

- `scrobr-<version>-universal.apk`
- `scrobr-<version>-arm64-v8a.apk`
- `scrobr-<version>-armeabi-v7a.apk`
- `scrobr-<version>-x86_64.apk`

The all-ABI workflow can also be run manually. Its `version` input is optional
(falling back to the selected tag), and `prerelease` defaults to on.

`.github/workflows/release.yml` is now **manual-dispatch only**. It builds the
universal APK and is useful for a one-off test build; it no longer runs on tag
pushes.

`.github/workflows/release-bundle.yml` is manual-dispatch only and requires a
version tag. It builds a signed `scrobr-<version>.aab` for Google Play, uploads
it as a workflow artifact, and attaches it to the GitHub release as a
pre-release.

### Signing

The workflow signs with a keystore supplied as repository secrets; without
them it falls back to the debug key so the build still succeeds.

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | base64 of the `.jks`/`.keystore` file |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password |
| `ANDROID_KEY_ALIAS` | key alias |
| `ANDROID_KEY_PASSWORD` | key password |

On Windows, produce the base64 value with:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("release.jks"))
```

The workflow decodes it to `android/app/release.keystore`, writes the ignored
`android/key.properties`, builds, and signs the release APK with it.

## API notes

The backend OpenAPI document is admin-only (`GET /openapi.json`). A local
snapshot can be regenerated under the ignored `.tmp/` directory when needed.
See `.skills/scrob-api/SKILL.md` for the API workflow and
`.skills/flutter-android/SKILL.md` for the local toolchain. See
[server feature coverage](PARITY.md#scrob-2410-through-2432) for native and web
controls. The server and its API remain fixed. Build outputs,
Flutter/Gradle caches and `.tmp/` are disposable and are not committed.

API keys can read/write data endpoints, but account, comments, connections and
`/admin/*` need a real JWT session. The app shows an API-key session as such and
opens the password-only screens when you sign in normally.

Deliberately out of scope: OIDC/SSO login and in-app video playback. Provider
linking (Jellyfin/Plex/Emby/Silo/Nuvio/Stremio/ARVIO and the cloud trackers,
with Silo support requiring Scrob 2.45+) is done in the Scrob web UI; the app
opens that page and manages existing connections.


## Fonts

The optional **Allo 1.2.4** typeface is by Josh Puckett and is bundled under the
SIL Open Font License 1.1. See [`assets/fonts/OFL.txt`](assets/fonts/OFL.txt).

Allo ships as a single variable face with three axes: `wght` (100-900), `ROND`
(roundness, 0-100) and `opsz` (optical size, 9-32). **Settings → Appearance →
Font** exposes them as sliders with a live preview; the app ships 400 / 10 / 10
(body weight, lightly rounded, body-text optical size) and Reset returns to it. Since Allo 1.2.0 the font also covers basic Cyrillic, so Russian,
Ukrainian, Belarusian, Bulgarian, Serbian and Macedonian text renders in Allo
instead of falling back to the system font.
