# Scrobr Privacy Policy

**Effective date:** 1 January 2027

Scrobr is an Android client for Scrob, self-hosted media tracking software.
This policy explains what the Scrobr app does with data. It does not describe
the Scrob server you choose to connect to — that server is controlled by you or
its operator, not by the Scrobr app developer.

## The short version

- Scrobr has **no developer-operated backend**, no analytics, no advertising,
  no tracking SDKs and no crash reporting.
- Scrobr does not send your personal data to the developer or to data brokers.
- Everything you save is stored on your Android device or sent to the Scrob
  server you configure, except for the requests to public services listed under
  **Network requests**.
- Calendar-release notifications are generated locally on your device.

## Information stored on your device

Scrobr stores the following in the app's private Android storage:

- The address of the Scrob server you enter.
- Account details you choose to save, including usernames and the session
  tokens, or API keys, of the accounts you keep signed in. Credentials are
  kept in Android's `EncryptedSharedPreferences`, not in the plain app
  preferences file. The plain preferences and saved-account list store only a
  non-secret identifier for an account without a user ID (the `key-` prefix
  plus the first 16 hex digits of a SHA-256 digest of its credential), never
  the credential itself; per-account preference names use that identifier.
- App preferences such as theme colours, font choice, time-zone display
  override, Home shortcut layout, calendar length, library visibility,
  notification settings and the recent searches you submit.
- Data the app has fetched from your server, so screens can open faster:
  API responses it caches, your profile and settings as last loaded, and the
  calendar. Loaded artwork is also kept in an image cache on the device.
- A copy of the list it reads for titles you follow, and watch marks that are
  still waiting to be sent to your server. These are stored per account under
  the non-secret identifier above; preference names do not contain a raw
  credential.
- Local data for calendar-release notifications: the release entries it
  schedules, their alarm times and notification IDs, the last sync time and
  error, a diagnostic log kept to the last 500 lines, and the TVmaze and TVDB
  lookups it cached. The log records request paths and status codes, the
  server host name, your display name, the phone's time zone and the IDs the
  phone assigns to its own notifications, never tokens or API keys.
  **Mark watched** on a release notification that could not reach your server
  is queued for retry with Android WorkManager: the queued job holds the
  media ids, the tap time and the account's non-secret identifier (`server`
  plus your user ID, or a short hash of the credential when the session has
  no user ID), never the token or API key. The queued mark is sent only while
  that same account is still signed in and is dropped if you sign out or
  switch account. If the server rejects it, a short "Not marked watched"
  notification is shown.
  Reminders belong to the session that created them: logging out, switching
  account or an expired sign-in clears the stored entries, pending alarms,
  posted notifications and the cached calendar; notification settings stay.
- Backup status information, including the name of the last backup written.
  Backup files themselves are written only to the folder you explicitly
  select.

Your password is sent to your server when you sign in. Scrobr does not save your
password; it stores the session token returned by the server. When you sign in
with an API key, it stores the key instead.

This local data is protected by Android's app sandbox. Credentials are
additionally encrypted with a key held in Android Keystore; the other local
data is not encrypted by the app. New credentials are written only to the
encrypted store and the saved-account list carries no secrets; plaintext
credential keys left by older versions are removed when the app migrates
them. Cached profile and settings are not loaded into an API-key session, and
a response that arrives after an account change is not written to the new
account's cache. GET requests to your server follow a redirect with your
credentials only while it stays on the same origin (or upgrades the same
host from `http` to `https`); a redirect to another host is followed without
them, and `https` to `http` is refused. Media-image requests carry the
session token and the public gate key, never the real API key.

## Network requests

Scrobr talks directly to the Scrob server you configure, normally through its
`/api/proxy` endpoints. Those requests include your session token or API key
and the media, history, list, calendar or account data needed for the screen
you are using. Your server and its operator can see your IP address and the
requests you make, subject to that server's own privacy practices.

The app also contacts these public services directly. TVmaze, TMDB and TVDB
require no account. For these requests Scrobr sends no session token, API key,
device identifier or account name: their content is the IP address your
connection comes from plus the data listed below.

- **TVmaze** (`api.tvmaze.com`). Two features use it, each with its own
  setting.

  - **TVmaze Asian dramas (experimental)** in Settings, **off by default**.
    When it is on, opening Discover → Shows sends the phone's date (today and
    tomorrow) and the country code (`KR`, `CN` or `JP`) to TVmaze's public
    schedule: six requests to `/schedule` per refresh, with
    `Accept: application/json`. The list is cached for 30 minutes, so a
    refresh within half an hour reuses it.
  - **Exact episode air times** in Settings → Notifications. This setting is
    **on by default**, but TVmaze is contacted only while **Calendar
    releases** (off by default) is also on. It makes the background calendar
    worker time notifications to TVmaze's airtimes instead of the
    release-date time. The worker runs about every six hours, and immediately
    when you turn the setting on or change the release time. For every
    episode releasing in the next seven days, the app asks TVmaze for the
    show's schedule data (`/lookup/shows?thetvdb=` followed by
    `/shows/{id}/episodes`), then caches the show's air times on the phone.
    Once an episode's air time is resolved, the app does not look that show
    up for it again. To find a show's TVDB ID, the app first asks your Scrob
    server (`/shows/{tmdb_id}`) about a show in your calendar that has only a
    TMDB ID; the TMDB ID itself is never sent to TVmaze. Each TVmaze request
    carries the user-agent string `Scrobr-Android`.

- **TMDB** (`image.tmdb.org`) and **TVDB** (`artworks.thetvdb.com`). Posters
  and other artwork are loaded through your server's image proxy. If one such
  request for a public TMDB or TVDB image fails, the app loads that image
  directly from the public service instead, without your credentials. When
  you sign in with an API key and have no session token, posters and artwork
  load directly from these services instead of through the proxy. These
  requests carry no credentials and no account details.

Links to external services such as YouTube, Trakt, GitHub, The Movie Database
or your Scrob web UI open in your browser or the relevant app. An item's
homepage link, if its page has one, opens the same way. These services receive
the request from your browser or app; Scrobr does not control them.

The Scrobr developer does not operate a server that receives your app data.

## Permissions

Scrobr declares these permissions in its Android manifest:

- **Internet** — to communicate with your Scrob server, the public services
  above and your browser.
- **Notifications** (`POST_NOTIFICATIONS`) — optional; Android asks when you
  turn on **Calendar releases**. The app also shows calendar notifications on
  older Android versions that do not have this permission.
- **Camera** (`CAMERA`) — optional; Android asks only when you open **Scan
  server QR**. The camera reads the QR code; the picture is not saved and a
  scanned code is not uploaded.
- **Microphone** (`RECORD_AUDIO`) — optional; Android asks only the first time
  you tap the voice-search button on the search screen. Opening the search
  screen or typing a search does not request it. Scrobr does not record or
  store audio itself. It hands speech recognition to the speech-recognition
  service on your device, which transcribes your speech and may send it to its
  own provider under that service's policy. A transcription is filled into the
  search field and used as a search query; recent searches are kept on the
  device.
- **Exact alarms** (`SCHEDULE_EXACT_ALARM`) — optional; used only for
  calendar-release notifications. On Android 12 and later the app asks you to
  allow alarms and reminders when you turn **Calendar releases** on, and
  falls back to less exact alarms if you do not. Without it, notifications may
  be late.
- **Start at boot** (`RECEIVE_BOOT_COMPLETED`) — used only to restore
  calendar-release notification alarms after the phone restarts, the clock or
  time zone changes, or the app is updated, while **Calendar releases** is
  on.
- **Folder access** (optional) — not a manifest permission: Android's folder
  picker lets you grant access to one folder for backups.

Scrobr does not request location, contacts, health, SMS or call-log access.

## Calendar-release notifications

If you enable **Calendar releases** (off by default), Scrobr periodically
checks your Scrob calendar from your device, about every six hours while the
phone has a network connection, and caches the results locally. When an
episode or movie is due to release, the app schedules an alarm and creates a
local Android notification on your device. No notification data is sent to the
developer or to a push service. If **Exact episode air times** is on, episode
lookups are also sent to TVmaze as described under **Network requests**.

You can turn this off at any time in **Settings → Notifications**.

## Backups

If you configure scheduled backups and choose a folder, Scrobr downloads a
backup from your Scrob server and writes it to that folder using Android's
Storage Access Framework. The backup contains your server's data and is not
encrypted by Scrobr. The app does not upload it anywhere else. Backup files
remain until you delete them or remove the folder. Scrobr keeps up to the
number of backups you set and deletes older ones only for the same server
(the file name carries the host and a short hash of the server address, as
`scrobr-backup-<host>-<hash>-<date>.bak`); files whose server cannot be read
from the name — backups named by older versions, another server's backups,
or anything else in the folder — are never deleted. A backup is written under a temporary `.part` name, checked and
renamed; if the folder cannot rename, it is copied and the temporary file is
removed. The server admin panel can
also save a database backup directly to the app's temporary storage and hand
it to Android's share sheet, where you choose where it goes. The temporary
copies of exports (`scrob-export-*.zip`) and database backups
(`scrob_backup_*.bak`) in the app's temporary folder are deleted when sharing
fails, and leftovers from earlier runs are deleted on the next export or when
the app starts. The newest copy is kept until then, because Android does not
report when the app or contact you picked has finished reading it. Files with
any other name are never touched.

## Sharing

Scrobr does not send your data to the developer, advertisers or data brokers.
Data is transmitted only to:

- the Scrob server you configure;
- TVmaze for the discovery row and exact air times, when you turn those
  settings on;
- public image services (TMDB and TVDB) for artwork;
- external sites or services you deliberately open from the app; and
- when you choose to share from the app (a movie or show link, an exported
  data ZIP, a database backup or the notification diagnostics): the app or
  contact you pick.

The app does not include third-party advertising or analytics SDKs.

## Retention and deletion

Local app data remains on your device until you clear the app's storage or
uninstall the app. Logging out removes the active session, that account's
saved credentials and its calendar reminders from the device; other saved
accounts stay signed in. Cached API responses, the saved profile and settings
and the calendar reminders are cleared when you sign out, switch account or
change server; recent searches and the notification log are not.

Data stored on your Scrob server is controlled by that server's operator. To
access, correct or delete it, use your server's account tools or contact its
administrator. The Scrobr app developer cannot access or delete data held on a
server they do not operate.

## Children

Scrobr is not directed at children under 13 and does not knowingly collect
personal information from children.

## Security

Use an HTTPS server address where possible. The app rejects plain `http://`
addresses except on private or local network hosts. The security of data
stored on your Scrob server depends on how that server is configured and
operated. No method of storage or transmission is completely secure.

## Changes

If this policy changes, the effective date above will be updated and the new
version will be published in this repository.

## Contact

For privacy questions, open an issue at
<https://github.com/driftywinds/scrobr/issues>.
