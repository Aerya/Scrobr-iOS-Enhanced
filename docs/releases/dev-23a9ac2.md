# Scrobr dev-23a9ac2 — Reliability and account safety

This preview makes offline watches, notifications, backups and saved accounts more dependable, and adds support for Scrob 2.45 features. It installs over your current version.

## What's new

**New features**

- **History** — select several entries to delete them together or change their date. Changing dates needs Scrob 2.45 or newer.
- **Next Up** — "New season" and "Season finale" labels appear when your server sends them.
- **Library** — adding a movie or show now asks when you collected it: choose **Today** or **Pick a date**. Closing the sheet adds nothing.
- **Silo** — Silo connections show their proper name, library choices and the option to skip unmatched titles.

**Watches and history**

- Watches saved offline keep the time you tapped, rather than the time they were sent.
- A watch the server refuses no longer blocks the ones behind it. You get a notice and can retry it.
- Undoing an unwatch brings back every play with its original date.
- Marking a season uses the episode order shown on screen.

**Notifications and backups**

- Tapping a release notification opens that movie or episode.
- Snoozed notifications keep their title, link and **Mark watched** button, and survive a restart.
- **Mark watched** from a notification retries when you are offline, and tells you if it cannot be saved.
- Scheduled backups, calendar refreshes and retries can now run when Android starts Scrobr in the background.
- A backup is checked before it replaces anything, and cleanup only removes backups from the same server.

**Accounts and privacy**

- Signing out of or switching between API-key accounts now works.
- API keys are no longer used in the names of stored settings, and are not passed on when a server redirects to another address.
- Release reminders are cleared when you sign out or change account.
- Plain HTTP to public servers is refused however the address is typed. Local network addresses still work.
- The microphone permission is requested only when you tap voice search.

**Lists, loading and display**

- Deleting selected lists works again and asks for confirmation first. The misleading Undo after deleting a list is gone.
- Library choices for Jellyfin, Emby and Silo connections are saved correctly. Previously, saving could clear them and sync every library.
- Home keeps your saved titles when a refresh fails, and long lists keep their rows and offer **Retry** when the next page fails.
- Pull to refresh in Library and Lists always asks the server for new data.
- Stalled downloads time out, while large exports, imports and backups get longer to start.
- Small text is larger, and sign-in errors are easier to understand.

## Test / verification

1. After updating, check that you are still signed in and that each saved account opens.
2. Swipe Scrobr away from recent apps, then check that a scheduled backup or reminder still arrives.
3. In **Settings**, run a backup to the folder you normally use.
4. On a release notification, try tapping it, snoozing it and using **Mark watched**.

These four have not been tested on a physical device yet.

## Notes

- Android versionCode **100656** (up from 100535 in v1.13.9). Choose the universal APK if you are unsure which architecture to use.
- If you use Jellyfin, Emby or Silo, open the connection and check your library choices. An earlier save may have cleared them.
- Backup files have a new name that identifies the server. Backups with the old name are kept and never deleted automatically, so remove them yourself when you no longer need them.
- Exporting your data requires signing in with a password rather than an API key.
- This preview also updates Android's encrypted storage library, `cached_network_image` and `path_provider`. No server changes are required.

**Full Changelog**: https://github.com/driftywinds/scrobr/compare/v1.13.9...dev-23a9ac2
