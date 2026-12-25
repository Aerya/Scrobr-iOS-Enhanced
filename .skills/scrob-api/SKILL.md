# Scrob API workflow

Scrob backend + PWA: <https://github.com/ellite/scrob>. The development baseline
is **Scrob 2.40.0**. See the [2.43.2 source review](../../docs/audits/2026-12-21-scrob-2.43.2.md)
for changes since that baseline. The app talks to the web origin's proxy:
`https://<host>/api/proxy/<backend-path>`.

## Auth

- `Authorization: Bearer <JWT>` for a normal login (`POST /auth/login`,
  form-urlencoded `username`, `password`, optional `remember`).
- Keep Scrobr's existing `X-Api-Key` behavior for login and older proxies.
  Scrob 2.43.0 also recognizes Bearer credentials at the proxy. The backend
  still checks each route. Device grants can carry `read` or `write` scope.
- Since 2.41.0, check `GET /auth/registration-status` for
  `setup_token_required` separately from `enabled`. When true, the first
  `POST /auth/register` requires `setup_token`. Use web setup with 1.13.7.
- `X-Api-Key: <key>` (or `?api_key=`) works only on endpoints that use
  `get_current_user_or_api_key`: media, history, lists, ratings, comments,
  calendar, profile reads, export, etc. Account/security and `/admin/*`
  endpoints require a real JWT admin session.
- `GET /media/image/...` is JWT-only (Authorization, `?token=`, or cookie); an
  API key is rejected. Native clients should attach Authorization to own-proxy
  images and rely on Dart/HTTP stripping it on cross-origin redirects to
  `image.tmdb.org`/`artworks.thetvdb.com`.
- `/docs`, `/redoc`, `/openapi.json` are admin-JWT only, not API-key. The live
  schema is kept at `.tmp/openapi.json` (gitignored); do not commit it.
- Login can return `{requires_2fa, temp_token}`; finish with
  `POST /auth/2fa/verify-login {temp_token, code}`.

## Live instance

Instance-specific values live in `.skills/local/scrob-api.md`, which is
gitignored. If that file is missing after a fresh clone, ask the maintainer for
the instance URL and test-account setup before running live probes.

Test keys belong in `.tmp/scrob.env` (also gitignored). Never commit keys.
Use admin credentials for read-only checks and the base user for mutations.

## Shapes worth remembering

- Poster/backdrop fields are absolute TMDB URLs (`https://image.tmdb.org/t/p/...`).
  The proxy accepts `/api/proxy/media/image/{size}/{path}` and 302s/caches.
  Relative profile avatars look like `/profile/avatar/{id}`.
- Paginated lists: `{page, page_size, total_pages, total_results, results}`.
- Media: `tmdb_id`, `type` (`movie` / `series` / `episode` / `person`),
  `in_library`, `watched`, `in_lists`, `user_rating`, `collection_pct`,
  `watch_pct`, `show_tmdb_id` (episodes).
- Movie detail: `GET /media/movie/{tmdb_id}` — cast, crew, release_dates,
  collection, recommendations at `/media/{type}/{id}/recommendations`.
- Show: `GET /shows/{tmdb_id}` (`seasons_meta`, `season_states`, `rewatch`);
  season `GET /shows/{id}/season/{n}`; episode
  `GET /shows/{id}/season/{n}/{e}`.
- History events: `{id, media, watched_at, progress_percent, completed, source}`.
- Watch: `POST /history {tmdb_id, media_type, watched_at?, completed?}`,
  `DELETE /history/item?tmdb_id&media_type`.
- Rating: `POST /ratings` with `RatingIn` (inspect OpenAPI), comments at
  `/comments`, lists at `/lists`, calendar at `/calendar`.

## Optional fields since 2.40.0

- Calendar entries may include `from_watchlist`. Keep merging server entries
  with the client's Following list. A missing flag is normal on older servers.
- `GET /history` accepts `show_tmdb_id` or `show_tvdb_id` with optional
  `season`, or a `list_id`. `POST /history/season` accepts `through_episode`
  for regular seasons. Omitting it preserves whole-season behavior. Confirm
  server support before offering a partial action on older versions.
- Lists expose `auto_remove_watched` and `auto_remove_include_earlier`.
  `GET /lists/removals` lists recent removals. The server keeps them for
  seven days. Scrobr 1.13.7 has no native restore control.

## Useful probes

```sh
node .tmp/sample_api.mjs     # saves live JSON to .tmp/samples
py .tmp/params.py            # key endpoint parameters
py .tmp/schemas.py           # UserSettings / profile schemas
```

Prefer `fetch` from Node or Python `urllib` for HTTPS: schannel/curl.exe is
broken in this sandbox (`SEC_E_NO_CREDENTIALS`), while Node/Python TLS works.
Git needs `-c http.sslBackend=openssl` for the same reason.
