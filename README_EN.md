# Scrobr iOS Enhanced

[Français](README.md) | **English**

A **[Scrob](https://github.com/ellite/scrob)** client for **iPhone and iPad**, with an **iOS IPA available in [Releases](https://github.com/Aerya/Scrobr-iOS-Enhanced/releases)**.

I would like to thank **[driftywinds](https://github.com/driftywinds)** for their work on **[Scrobr](https://github.com/driftywinds/scrobr)**, the original project on which this iOS port is based.

The IPA available in **[Releases](https://github.com/Aerya/Scrobr-iOS-Enhanced/releases)** must be **sideloaded on iOS** using, for example, SideStore, AltStore Classic or Sideloadly. Keep the widget extension and App Groups when installing.

GitHub Actions keeps test builds for 3 days. IPAs published in Releases remain available after that period.

[AltStore and SideStore update feed](https://raw.githubusercontent.com/Aerya/Scrobr-iOS-Enhanced/main/altstore.json)

**The interface is available in English and French.** Choose the language in the app settings, or follow the system language.

**Direct SeerrNG or server-managed Seerr and SeerrCatalog.** [Choose your connection](#direct-seerrng).

The fork [checks Scrobr for updates](IOS.md#synchronisation) every three days. Automatic merges require a conflict-free integration and successful Flutter, Android and iOS checks on the same commit. After each automatic merge, GitHub publishes the tested IPA, its SHA-256 checksum, the source archive and the JSON file, then updates the AltStore and SideStore feed.

## Since Scrobr 1.13.9

Queued watch actions stay with their account. Switching accounts clears iOS reminders and the widget calendar while keeping notification preferences. The client also prevents API keys from being forwarded on redirects.

## Scrobr 1.13.9

- Use the dashboard to reorder or hide home sections. Choose grid or list views separately for movies, shows and Next Up.
- Filter watch history by show, season or list. After confirmation, you can mark aired episodes as watched through the episode you select.
- Spoiler settings let you hide details for unwatched episodes and temporarily reveal them on the episode page.

## Scrobr 1.13.6

This update includes dropdown menu fixes from `material_ui` 1.13.0 and updates `cached_network_image` to 4.1.1 for poster and backdrop caching.

## Integrated Scrobr 1.13.5 updates

- The calendar opens on today, keeps past days accessible by scrolling up and counts upcoming items only. Changing the interval or refreshing returns to today.
- The optional Allo 1.2.4 font offers weight, roundness and optical-size controls, a live preview, saved preferences and reset to 400 / 10 / 10. The system font remains available.
- Flutter dependencies and Android workflows include the original project's updates. The iOS port, widget, notifications and Seerr/SeerrCatalog requests are preserved.

## Direct SeerrNG

Open **Settings > SeerrNG**, enter the HTTPS address of your [SeerrNG](https://github.com/snapetech-org/seerrng) server and choose **Jellyfin / Emby** with your username or **Local account** with your email. Enter your password, tap **Connect SeerrNG** and check the account name.

This optional connection belongs to the current Scrob profile on this device. The iOS Keychain stores the session without the password. No administrator key is needed. Plex, SSO and Quick Connect sign-in are not supported.

Open a movie or series with a TMDB ID to see your SeerrNG account, availability, request status and watchlist membership.

- **Add to watchlist** and **Remove from watchlist** update your personal SeerrNG watchlist. **Add to list** still manages Scrob lists.
- **Request** creates a SeerrNG request after confirmation. Pick specific seasons or all missing seasons. Your server's permissions, quotas, approval rules and watchlist automation apply.
- Tap refresh to check for external changes. If your session expires, disconnect and sign in again.

Direct mode requires no SeerrCatalog or bridge. Errors never forward actions to another service.

## Seerr and SeerrCatalog via Scrob

This is the default mode. Use **Disconnect SeerrNG** to return to the request provider configured by your Scrob server. The following steps apply to [Scrob-Enhanced](https://github.com/Aerya/Scrob-Enhanced).

- **[Seerr](https://github.com/seerr-team/seerr)**: requests use the linked Seerr account and follow its permissions, quotas and approval rules.
- **[SeerrCatalog](https://github.com/Aerya/Stremio-Seerr-Catalog)**: movies and TV shows are added directly to the linked personal catalog, without Seerr approval. SeerrCatalog is a Seerr connector for Stremio and [Ether-Remix](https://github.com/Remix-Media/Ether-Remix); adding an item does not guarantee immediate source availability.

### Setup for the iOS app

1. In the **Scrob-Enhanced web interface**, open **Connections → Media Managers** and choose **Seerr** or **SeerrCatalog**.
2. Enter the instance URL and its API key. For SeerrCatalog, find these values in SeerrCatalog's **Settings → Connect to Scrob** section.
3. Click **Test and retrieve**, link your Scrob account to the destination account, then enable and save the connector. Only one destination can be active; disable and save the other one first if necessary.
4. In Scrobr on iPhone or iPad, connected to that server, open a movie or TV show and tap **Request**. The server must allow requests for that account.

API keys stay on the server: no Seerr or SeerrCatalog key needs to be entered in the app. The destination is selected on the server, not separately for each request in the app. The direct SeerrCatalog connector adds entire TV shows and requires a TMDB ID. Setting up the catalog in Stremio or Ether-Remix is a separate step.

See the [Scrob-Enhanced connector guide](https://github.com/Aerya/Scrob-Enhanced#readme) and [SeerrCatalog documentation](https://github.com/Aerya/Stremio-Seerr-Catalog/blob/main/README.en.md).

For an introduction to the project, its features and documentation, see the **[original README](https://github.com/driftywinds/scrobr/blob/main/README.md)**.

Distributed under the **[AGPL-3.0 license](LICENSE)**. The original developer's credits are preserved.

## Requesting content

The "Request" button on a movie page, with the destination configured on the server.

<p align="center">
  <img src="docs/screenshots/ios/request-content-en.png" width="310" alt="Request button on a movie page">
</p>

## iPhone screenshots

<p align="center">
  <img src="docs/screenshots/ios/accueil.png" width="230" alt="Home and TV show tracking on iPhone">
  <img src="docs/screenshots/ios/exploration.png" width="230" alt="Movie discovery on iPhone">
</p>
<p align="center">
  <img src="docs/screenshots/ios/fiche-film.png" width="230" alt="Movie details on iPhone">
  <img src="docs/screenshots/ios/reglages.png" width="230" alt="Scrobr settings on iPhone">
</p>
