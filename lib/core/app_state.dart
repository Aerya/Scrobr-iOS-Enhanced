import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';
import 'accent.dart';
import 'accounts.dart';
import 'api.dart';
import 'api_cache.dart';
import 'app_time.dart';
import 'calendar_notification_plan.dart';
import 'calendar_notification_sync.dart';
import 'calendar_notifications.dart';
import 'font_variants.dart';
import 'fonts.dart';
import 'format.dart';
import 'friendly_error.dart';
import 'home_shortcuts.dart';
import 'image_urls.dart';
import 'secure_store.dart';
import 'seerrng.dart';
import 'server_security.dart';
import 'session.dart';
import 'timing.dart';
import 'watch_sync.dart';

const _kServer = 'scrobr_server';
const _kToken = 'scrob_token';
const _kApiKey = 'scrob_api_key';
const _kShowLibrary = 'scrobr_show_library';
const _kCalendarDays = 'scrobr_calendar_days';
const _kCalendarNotifications = 'scrobr_calendar_notifications';
const _kNotificationMinutes = 'scrobr_notification_minutes';
const _kNotificationCalendarCache = 'scrobr_notification_calendar_cache';
const _kNotificationExact = 'scrobr_notification_exact';
const _kTvmazeDiscovery = 'scrobr_tvmaze_discovery';
const _kNotifyShows = 'scrobr_notify_shows';
const _kNotifyMovies = 'scrobr_notify_movies';
const _kFollowingListIdPrefix = 'scrobr_following_list_id:';
const _kFollowingMirrorPrefix = 'scrobr_following_mirror:';
const _kLegacyFollowingListId = 'scrobr_following_list_id';
const _kLegacyFollowingMirror = 'scrobr_following_mirror';
const _kWatchQueuePrefix = 'scrobr_watch_queue:';
const _kCachedMe = 'scrobr_cached_me:';
const _kCachedSettings = 'scrobr_cached_settings:';
const _kLanguage = 'scrobr_language';
const _kFontId = 'scrobr_font_id';
const _kAlloFont = 'scrobr_allo_font';
const _kTimeZone = 'scrobr_time_zone';
const _kHomeShortcuts = 'scrobr_home_shortcuts';
const kFollowingListName = 'Following · Calendar';
const _kFollowingMarker = 'Calendar follows created by Scrobr.';

class AppState extends ChangeNotifier {
  AppState({String? initialServer, this.httpClient})
    : server = normalizeOrigin(initialServer ?? '');

  late SharedPreferences _prefs;
  ApiClient? _client;

  /// Transport for every API client this state creates. Null uses the real
  /// platform client; tests inject a fake.
  final http.Client? httpClient;

  String server;
  String? token;
  String? apiKey;
  Map<String, dynamic>? me;
  Map<String, dynamic>? settings;
  bool initialized = false;
  bool showLibraryTab = false;
  bool calendarNotifications = false;
  int calendarNotificationMinutes = defaultCalendarNotificationMinutes;
  bool calendarExactTimes = true;
  bool tvmazeDiscovery = false;
  bool notifyShows = true;
  bool notifyMovies = true;
  int calendarDays = 21;
  String accentId = defaultAccentId;
  String? accentSolidId;
  String languageCode = 'system';
  String fontId = 'system';
  AlloFont alloFont = defaultAlloFont;
  String? timeZoneId;
  List<String> homeShortcutOrder = [...defaultHomeShortcutIds];
  Set<String> hiddenHomeShortcuts = {};
  final Set<int> _watchedMovieIds = {};
  final List<QueuedWatch> _watchQueue = [];
  final List<QueuedWatch> _watchSending = [];
  List<QueuedWatch> lastWatchBatch = const [];
  DateTime? watchFlushAt;
  DateTime? lastWatchSyncAt;
  String? watchSyncError;
  bool watchSyncing = false;
  Timer? _watchTimer;
  int _watchRetryAttempt = 0;
  // Bumped whenever the watch queue state is replaced (account change, clear,
  // load). An in-flight flush compares it and stops touching shared state.
  int _queueGeneration = 0;
  // Keys the running flush has finished (sent, already recorded or dropped as
  // rejected) whose removal from storage may still be pending. A reload that
  // arrives meanwhile must not merge them back from the stored batch.
  final Set<String> _watchFlushFinished = {};
  AppLifecycleListener? _lifecycle;
  String? sessionError;
  List<SavedAccount> _accounts = const [];
  late ApiCache _apiCache;

  bool get hasServer => server.isNotEmpty;
  bool get isLoggedIn => token != null || apiKey != null;
  bool get isApiKeyMode => token == null && apiKey != null;
  bool get isAdmin => me?.b('is_admin') ?? false;
  int? get userId => me?.i('id');
  List<SavedAccount> get accounts => List<SavedAccount>.unmodifiable(_accounts);
  String get currentAccountKey => accountIdentity(
    server: server,
    userId: userId,
    token: token,
    apiKey: apiKey,
  );
  String get displayName =>
      me?.s('display_name') ??
      me?.s('username') ??
      (isApiKeyMode ? tr("API key") : tr("Scrob user"));
  String? get fontFamily => appFontById(fontId).family;
  String get origin => server;
  String get proxyUrl => hasServer ? '$server/api/proxy' : '';

  ApiClient get client {
    if (!hasServer) {
      throw StateError(tr("No Scrob server configured"));
    }
    return _client ??= ApiClient(
      baseUrl: proxyUrl,
      token: token,
      apiKey: apiKey,
      client: httpClient,
    );
  }

  static String normalizeOrigin(String value) {
    var s = value.trim();
    if (s.isEmpty) return '';
    final lower = s.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      s = 'https://$s';
    }
    s = s.replaceAll(RegExp(r'/+$'), '');
    if (s.endsWith('/api/proxy')) {
      s = s.substring(0, s.length - '/api/proxy'.length);
    }
    // Uri lowercases the scheme and host itself (so per-server prefs keys and
    // equality checks do not depend on how the address was typed) and keeps
    // the port, path, query and fragment as written. Values that do not parse
    // are returned unchanged.
    final uri = Uri.tryParse(s);
    if (uri == null || uri.scheme.isEmpty || uri.host.isEmpty) return s;
    return uri.toString();
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    languageCode = _prefs.getString(_kLanguage) ?? 'system';
    if (!const ['system', 'en', 'fr'].contains(languageCode))
      languageCode = 'system';
    AppStrings.languageCode = AppStrings.resolve(
      languageCode,
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
    final storedServer = _prefs.getString(_kServer) ?? '';
    server = normalizeOrigin(storedServer);
    showLibraryTab = _prefs.getBool(_kShowLibrary) ?? false;
    calendarNotifications = _prefs.getBool(_kCalendarNotifications) ?? false;
    calendarNotificationMinutes =
        (_prefs.getInt(_kNotificationMinutes) ??
                defaultCalendarNotificationMinutes)
            .clamp(0, 24 * 60 - 1)
            .toInt();
    calendarExactTimes = _prefs.getBool(_kNotificationExact) ?? true;
    tvmazeDiscovery = _prefs.getBool(_kTvmazeDiscovery) ?? false;
    notifyShows = _prefs.getBool(_kNotifyShows) ?? true;
    notifyMovies = _prefs.getBool(_kNotifyMovies) ?? true;
    calendarDays = ((_prefs.getInt(_kCalendarDays) ?? 21).clamp(1, 90)).toInt();
    accentId = _prefs.getString(accentPrefKey) ?? defaultAccentId;
    accentSolidId = _prefs.getString(accentSolidPrefKey);
    fontId = appFontById(_prefs.getString(_kFontId)).id;
    _loadAlloFont();
    _applyAlloFont();
    final storedZone = _prefs.getString(_kTimeZone);
    timeZoneId = AppTime.isValidZone(storedZone) ? storedZone : null;
    AppTime.initialize(timeZoneId);
    _loadHomeShortcuts();
    applyAccent(accentId);
    applySolidAccent(accentSolidId);
    token = await SecureStore.read('active_token');
    apiKey = await SecureStore.read('active_api_key');
    token ??= _prefs.getString(_kToken);
    apiKey ??= _prefs.getString(_kApiKey);
    _accounts = SavedAccount.decode(_prefs.getString(accountsKey));
    final legacyServers = <String>{};
    if (storedServer.isNotEmpty && storedServer != server) {
      legacyServers.add(storedServer);
    }
    for (final account in _accounts) {
      if (normalizeOrigin(account.server) != account.server) {
        legacyServers.add(account.server);
      }
    }
    for (final legacy in legacyServers) {
      await _migrateLegacyServerCase(
        legacy,
        writeServerPref: legacy == storedServer,
      );
    }
    await _migrateCredentialStorage();
    await _migrateLegacyAccountPrefs();
    _hydrateCachedSession();
    await _restoreSeerr();
    await _migrateLegacyFollowingPrefs();
    await _loadWatchQueue();
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        if (_watchQueue.isNotEmpty && !watchSyncing) {
          unawaited(flushWatchQueue());
        }
      },
    );
    _apiCache = ApiCache(_prefs, currentAccountKey);
    // Cached prefs/session make the first frame useful immediately. The
    // network refresh runs in the background instead of blocking startup.
    await CalendarNotifications.setLanguage(languageCode);
    initialized = true;
    notifyListeners();
    if (hasServer && token != null && token!.isNotEmpty) {
      unawaited(_refreshSessionAfterStartup());
    }
  }

  Future<void> _refreshSessionAfterStartup() async {
    try {
      await _loadSession();
      await _rememberCurrentAccount();
      await _loadWatchQueue();
      notifyListeners();
    } on ApiException catch (e) {
      if (e.isUnauthorized && await _sessionIsInvalid()) {
        await _clearCredentials();
      } else {
        sessionError = e.message;
        notifyListeners();
      }
    } catch (e) {
      sessionError = friendlyError(e);
      notifyListeners();
    }
  }

  String get _cachedMeKey => '$_kCachedMe$server';
  String get _cachedSettingsKey => '$_kCachedSettings$server';

  void _hydrateCachedSession() {
    if (!hasServer) return;
    // The cached profile and settings belong to the token session that wrote
    // them. An API-key session must not adopt another user's identity.
    if (isApiKeyMode) return;
    final cachedMe = _prefs.getString(_cachedMeKey);
    if (cachedMe != null && cachedMe.isNotEmpty) {
      try {
        me = asMap(jsonDecode(cachedMe));
      } catch (_) {
        // A corrupt cache must not block the live session.
      }
    }
    final cachedSettings = _prefs.getString(_cachedSettingsKey);
    if (cachedSettings != null && cachedSettings.isNotEmpty) {
      try {
        settings = asMap(jsonDecode(cachedSettings));
      } catch (_) {
        // Keep live settings when they arrive.
      }
    }
  }

  Future<void> _cacheSession() async {
    if (!hasServer || isApiKeyMode) return;
    if (me != null) {
      await _prefs.setString(_cachedMeKey, jsonEncode(me));
    }
    if (settings != null) {
      await _prefs.setString(_cachedSettingsKey, jsonEncode(settings));
    }
  }

  Future<void> _clearCachedSession() async {
    if (!hasServer) return;
    await _prefs.remove(_cachedMeKey);
    await _prefs.remove(_cachedSettingsKey);
  }

  /// Moves legacy plaintext credentials into EncryptedSharedPreferences and
  /// rewrites the saved-account list without secret fields. Accounts saved
  /// before identity digests existed are re-keyed: their `server|name` id and
  /// the SecureStore entries stored under it move to the digest identity.
  Future<void> _migrateCredentialStorage() async {
    var changed = false;
    if (token != null && token!.isNotEmpty) {
      if (await SecureStore.write('active_token', token)) {
        await _prefs.remove(_kToken);
        changed = true;
      }
    }
    if (apiKey != null && apiKey!.isNotEmpty) {
      if (await SecureStore.write('active_api_key', apiKey)) {
        await _prefs.remove(_kApiKey);
        changed = true;
      }
    }
    bool hasSecret(String? value) => value != null && value.isNotEmpty;
    final rewritten = <SavedAccount>[];
    final pendingDeletes = <String>[];
    var blockedByInlineFailure = false;
    for (final stored in _accounts) {
      var account = stored;
      var accountToken = account.token;
      var accountApiKey = account.apiKey;
      final hadInlineSecrets = accountToken != null || accountApiKey != null;
      if (account.userId == null) {
        // Sessions without a user id (API keys and profile-less tokens) are
        // identified by a digest of their credential. Accounts saved under
        // the old `server|name` id move to that id here, together with their
        // SecureStore entries.
        final legacyKey =
            account.accountId ?? '${account.server}|${account.name}';
        if (!hasSecret(accountToken) && !hasSecret(accountApiKey)) {
          accountToken = await SecureStore.read(_accountTokenKey(legacyKey));
          accountApiKey = await SecureStore.read(_accountApiKeyKey(legacyKey));
          if (!hasSecret(accountToken) && !hasSecret(accountApiKey)) {
            // Nothing could be read (absent or a locked keystore): leave the
            // row and its entries untouched and retry on the next start.
            rewritten.add(stored);
            continue;
          }
        }
        final nextId = accountIdentity(
          server: account.server,
          token: accountToken,
          apiKey: accountApiKey,
        );
        if (nextId == '${account.server}|') {
          rewritten.add(stored);
          continue;
        }
        account = account.withAccountId(nextId);
        final moved = account.key != legacyKey;
        final needsWrites = moved || hadInlineSecrets;
        var wrote = true;
        if (needsWrites) {
          if (hasSecret(accountToken)) {
            wrote =
                await SecureStore.write(
                  _accountTokenKey(account.key),
                  accountToken,
                ) &&
                wrote;
          }
          if (hasSecret(accountApiKey)) {
            wrote =
                await SecureStore.write(
                  _accountApiKeyKey(account.key),
                  accountApiKey,
                ) &&
                wrote;
          }
        }
        if (!wrote) {
          // Leave the old entries for the next start instead of risking them.
          rewritten.add(stored);
          if (hadInlineSecrets) blockedByInlineFailure = true;
          continue;
        }
        if (moved) {
          if (hasSecret(accountToken)) {
            pendingDeletes.add(_accountTokenKey(legacyKey));
          }
          if (hasSecret(accountApiKey)) {
            pendingDeletes.add(_accountApiKeyKey(legacyKey));
          }
        }
        if (moved || hadInlineSecrets) changed = true;
        rewritten.add(account.withoutSecrets());
      } else {
        final legacyKey = '${account.server}|${account.name}';
        final currentKey = account.key;
        String? legacyTokenKey;
        String? legacyApiKeyKey;
        var wrote = true;
        if (legacyKey != currentKey) {
          // Before account digests, an entry without a user id was addressed
          // by `server|name` even after a profile load gave it a user id.
          final legacyToken = await SecureStore.read(
            _accountTokenKey(legacyKey),
          );
          if (hasSecret(legacyToken)) {
            final currentToken = await SecureStore.read(
              _accountTokenKey(currentKey),
            );
            final keep = hasSecret(currentToken) ? currentToken : legacyToken;
            final ok = await SecureStore.write(
              _accountTokenKey(currentKey),
              keep,
            );
            if (ok) {
              legacyTokenKey = _accountTokenKey(legacyKey);
              if (!hasSecret(accountToken) && !hasSecret(currentToken)) {
                accountToken = legacyToken;
              }
            } else {
              wrote = false;
            }
          }
          final legacyApiKey = await SecureStore.read(
            _accountApiKeyKey(legacyKey),
          );
          if (hasSecret(legacyApiKey)) {
            final currentApiKey = await SecureStore.read(
              _accountApiKeyKey(currentKey),
            );
            final keep = hasSecret(currentApiKey)
                ? currentApiKey
                : legacyApiKey;
            final ok = await SecureStore.write(
              _accountApiKeyKey(currentKey),
              keep,
            );
            if (ok) {
              legacyApiKeyKey = _accountApiKeyKey(legacyKey);
              if (!hasSecret(accountApiKey) && !hasSecret(currentApiKey)) {
                accountApiKey = legacyApiKey;
              }
            } else {
              wrote = false;
            }
          }
        }
        if (hadInlineSecrets) {
          if (hasSecret(accountToken)) {
            wrote =
                await SecureStore.write(
                  _accountTokenKey(currentKey),
                  accountToken,
                ) &&
                wrote;
          }
          if (hasSecret(accountApiKey)) {
            wrote =
                await SecureStore.write(
                  _accountApiKeyKey(currentKey),
                  accountApiKey,
                ) &&
                wrote;
          }
        }
        if (!wrote) {
          // Leave the legacy entries for the next start; do not rewrite a row
          // whose secrets were not safely stored.
          rewritten.add(stored);
          if (hadInlineSecrets) blockedByInlineFailure = true;
          continue;
        }
        if (legacyTokenKey != null) pendingDeletes.add(legacyTokenKey);
        if (legacyApiKeyKey != null) pendingDeletes.add(legacyApiKeyKey);
        if (hadInlineSecrets) changed = true;
        rewritten.add(account.withoutSecrets());
      }
    }
    if (changed && !blockedByInlineFailure) {
      final next = [for (final account in rewritten) account.withoutSecrets()];
      final wroteAccounts = await _prefs.setString(
        accountsKey,
        SavedAccount.encode(next),
      );
      if (wroteAccounts) {
        _accounts = next;
        for (final key in pendingDeletes) {
          await SecureStore.delete(key);
        }
      }
    } else if (!changed && !blockedByInlineFailure) {
      for (final key in pendingDeletes) {
        await SecureStore.delete(key);
      }
    }
  }

  String _accountTokenKey(String accountKey) => 'account_token:$accountKey';
  String _accountApiKeyKey(String accountKey) => 'account_api_key:$accountKey';

  /// The secrets SecureStore holds for [account], if any. Used by the legacy
  /// prefs migration after the account rows have been stripped.
  Future<List<String>?> _storedSecretsFor(SavedAccount account) async {
    final token = await SecureStore.read(_accountTokenKey(account.key));
    final apiKey = await SecureStore.read(_accountApiKeyKey(account.key));
    return [
      if (token != null && token.isNotEmpty) token,
      if (apiKey != null && apiKey.isNotEmpty) apiKey,
    ];
  }

  /// Renames every per-account SharedPreferences entry whose name embeds a
  /// raw credential (the old fallback id was the key or token itself) to the
  /// digest identity and deletes the old names. The old response-cache rows
  /// are deleted instead of renamed, so nothing is left behind containing the
  /// credential. Idempotent: once renamed there is nothing to match.
  Future<void> _migrateLegacyAccountPrefs() async {
    // _migrateCredentialStorage already stripped secrets from the account
    // rows; read them back from SecureStore so the per-account prefs named
    // after those credentials are still found.
    final secrets = <String>{
      if (apiKey != null && apiKey!.isNotEmpty) apiKey!,
      if (token != null && token!.isNotEmpty) token!,
      for (final account in _accounts) ...[
        if (account.apiKey != null && account.apiKey!.isNotEmpty)
          account.apiKey!,
        if (account.token != null && account.token!.isNotEmpty) account.token!,
        ...?await _storedSecretsFor(account),
      ],
    };
    if (secrets.isEmpty) return;
    const accountPrefPrefixes = [
      _kWatchQueuePrefix,
      _kFollowingListIdPrefix,
      _kFollowingMirrorPrefix,
      ApiCache.persistedPrefix,
    ];
    for (final key in _prefs.getKeys().toList()) {
      final prefix = accountPrefPrefixes.firstWhere(
        (candidate) => key.startsWith(candidate),
        orElse: () => '',
      );
      if (prefix.isEmpty) continue;
      final rest = key.substring(prefix.length);
      if (prefix == ApiCache.persistedPrefix) {
        // Cache rows were `<account>:<path>`: drop every row whose name
        // embeds a credential, whatever follows it.
        if (!secrets.any(rest.contains)) continue;
        await _prefs.remove(key);
        continue;
      }
      final secret = secrets.firstWhere(
        (candidate) => rest.endsWith(candidate),
        orElse: () => '',
      );
      if (secret.isEmpty) continue;
      final oldId = rest.substring(0, rest.length - secret.length);
      // The old id was `<server>|<credential>`: keep the server, derive the
      // new identity from the credential that was embedded in the name.
      final separator = oldId.lastIndexOf('|');
      final legacyServer = separator < 0
          ? oldId
          : oldId.substring(0, separator);
      final nextKey =
          '$prefix${accountIdentity(server: normalizeOrigin(legacyServer), apiKey: secret)}';
      if (nextKey == key) continue;
      final value = _prefs.get(key);
      if (value == null) continue;
      // Write the replacement first; remove the credential-named key only
      // after the write succeeded. An existing replacement wins (an earlier
      // partial run may already hold newer rows).
      var wrote = false;
      if (_prefs.containsKey(nextKey)) {
        wrote = true;
      } else if (value is String) {
        wrote = await _prefs.setString(nextKey, value);
      } else if (value is int) {
        wrote = await _prefs.setInt(nextKey, value);
      } else if (value is List<String>) {
        wrote = await _prefs.setStringList(nextKey, value);
      }
      if (wrote) await _prefs.remove(key);
    }
  }

  /// Older builds stored the server exactly as typed. Now that origins are
  /// lowercased, a stored `https://Scrob.Example` would no longer match its
  /// cached profile, queues and saved accounts. Move every per-server row
  /// (and each account with its SecureStore entries) to the normalized
  /// origin. Replacements are written before the old rows are removed; an
  /// unreadable or unwritable keystore entry leaves that account, and the
  /// stored server, for the next start instead of losing data.
  Future<bool> _migrateLegacyServerCase(
    String storedServer, {
    required bool writeServerPref,
  }) async {
    final normalized = normalizeOrigin(storedServer);
    if (storedServer.isEmpty ||
        normalized.isEmpty ||
        storedServer == normalized) {
      return true;
    }
    var complete = true;
    for (final prefix in [_kCachedMe, _kCachedSettings]) {
      if (!await _movePref('$prefix$storedServer', '$prefix$normalized')) {
        complete = false;
      }
    }
    const serverPrefixes = [
      _kWatchQueuePrefix,
      _kFollowingListIdPrefix,
      _kFollowingMirrorPrefix,
      'scrobr_list_sort:',
    ];
    for (final key in _prefs.getKeys().toList()) {
      final prefix = serverPrefixes.firstWhere(
        (candidate) => key.startsWith('$candidate$storedServer|'),
        orElse: () => '',
      );
      if (prefix.isEmpty) continue;
      final oldPrefix = '$prefix$storedServer|';
      final nextKey = '$prefix$normalized|${key.substring(oldPrefix.length)}';
      if (!await _movePref(key, nextKey)) complete = false;
    }
    final rewritten = <SavedAccount>[];
    final pendingDeletes = <String>[];
    var accountsChanged = false;
    for (final stored in _accounts) {
      if (stored.server != storedServer) {
        rewritten.add(stored);
        continue;
      }
      if (stored.token != null || stored.apiKey != null) {
        // Inline legacy secrets are handled by the credential migration;
        // leave this row on the old server so that pass can run safely.
        complete = false;
        rewritten.add(stored);
        continue;
      }
      final oldAccountId = stored.accountId;
      final oldAccountKey = stored.key;
      String? newAccountId;
      if (oldAccountId != null && oldAccountId.startsWith('$storedServer|')) {
        newAccountId =
            '$normalized|${oldAccountId.substring(storedServer.length + 1)}';
      } else {
        newAccountId = oldAccountId;
      }
      final updated = SavedAccount(
        server: normalized,
        name: stored.name,
        userId: stored.userId,
        avatarUrl: stored.avatarUrl,
        accountId: newAccountId,
      );
      final newAccountKey = updated.key;
      if (oldAccountKey == newAccountKey) {
        rewritten.add(updated);
        continue;
      }
      final oldTokenKey = _accountTokenKey(oldAccountKey);
      final oldApiKeyKey = _accountApiKeyKey(oldAccountKey);
      final oldToken = await SecureStore.read(oldTokenKey);
      final oldApiKey = await SecureStore.read(oldApiKeyKey);
      if (oldToken == null && oldApiKey == null) {
        // Unknown whether entries exist (absent or unreadable): do not orphan
        // this account; retry on the next start.
        complete = false;
        rewritten.add(stored);
        continue;
      }
      var wrote = true;
      if (oldToken != null && oldToken.isNotEmpty) {
        final keyName = _accountTokenKey(newAccountKey);
        final existing = await SecureStore.read(keyName);
        final keep = existing != null && existing.isNotEmpty
            ? existing
            : oldToken;
        wrote = await SecureStore.write(keyName, keep) && wrote;
      }
      if (oldApiKey != null && oldApiKey.isNotEmpty) {
        final keyName = _accountApiKeyKey(newAccountKey);
        final existing = await SecureStore.read(keyName);
        final keep = existing != null && existing.isNotEmpty
            ? existing
            : oldApiKey;
        wrote = await SecureStore.write(keyName, keep) && wrote;
      }
      if (!wrote) {
        complete = false;
        rewritten.add(stored);
        continue;
      }
      if (oldToken != null && oldToken.isNotEmpty) {
        pendingDeletes.add(oldTokenKey);
      }
      if (oldApiKey != null && oldApiKey.isNotEmpty) {
        pendingDeletes.add(oldApiKeyKey);
      }
      rewritten.add(updated);
      accountsChanged = true;
    }
    if (accountsChanged) {
      final wroteAccounts = await _prefs.setString(
        accountsKey,
        SavedAccount.encode(rewritten),
      );
      if (wroteAccounts) {
        _accounts = rewritten;
        for (final key in pendingDeletes) {
          await SecureStore.delete(key);
        }
      } else {
        complete = false;
      }
    }
    if (!complete) return false;
    if (!writeServerPref) return true;
    final wroteServer = await _prefs.setString(_kServer, normalized);
    if (wroteServer) server = normalized;
    return wroteServer;
  }

  /// Writes [oldKey]'s value under [newKey] and only then removes [oldKey].
  /// An existing value under [newKey] wins (an earlier partial run may hold
  /// newer rows). Returns false when the replacement could not be written;
  /// the old row is kept then.
  Future<bool> _movePref(String oldKey, String newKey) async {
    final value = _prefs.get(oldKey);
    if (value == null) return true;
    if (!_prefs.containsKey(newKey)) {
      bool wrote = false;
      if (value is String) {
        wrote = await _prefs.setString(newKey, value);
      } else if (value is int) {
        wrote = await _prefs.setInt(newKey, value);
      } else if (value is bool) {
        wrote = await _prefs.setBool(newKey, value);
      } else if (value is double) {
        wrote = await _prefs.setDouble(newKey, value);
      } else if (value is List<String>) {
        wrote = await _prefs.setStringList(newKey, value);
      }
      if (!wrote) return false;
    }
    await _prefs.remove(oldKey);
    return true;
  }

  void _assertServerAllowed() {
    if (isCleartextBlocked(server)) {
      throw ApiException(
        0,
        insecureServerHint(server) ?? tr("HTTPS is required for this server."),
      );
    }
  }

  Future<void> _loadSession() async {
    _assertServerAllowed();
    sessionError = null;
    me = asMap(await client.get('/auth/me'));
    try {
      settings = asMap(await client.get('/auth/settings'));
    } catch (_) {
      // Keep cached settings when the server cannot answer right now.
    }
    await _cacheSession();
  }

  Future<Map<String, dynamic>> login(
    String username,
    String password, {
    bool remember = false,
  }) async {
    _assertServerAllowed();
    final result = asMap(
      await ApiClient(baseUrl: proxyUrl, client: httpClient).postForm(
        '/auth/login',
        {
          'username': username.trim(),
          'password': password,
          'remember': remember,
        },
      ),
    );
    if (result['requires_2fa'] == true) return result;
    await _applyToken(result.s('access_token')!);
    return result;
  }

  Future<Map<String, dynamic>> completeTwoFactor(
    String tempToken,
    String code,
  ) async {
    final result = asMap(
      await ApiClient(baseUrl: proxyUrl, client: httpClient).post(
        '/auth/2fa/verify-login',
        {'temp_token': tempToken, 'code': code.trim()},
      ),
    );
    await _applyToken(result.s('access_token')!);
    return result;
  }

  Future<void> _applyToken(String value) async {
    token = value;
    apiKey = null;
    _client = null;
    await SecureStore.write('active_token', value);
    await SecureStore.delete('active_api_key');
    await _prefs.remove(_kToken);
    await _prefs.remove(_kApiKey);
    await _loadSession();
    await _rememberCurrentAccount();
    // Signing in with a token is an account change: nothing from the
    // previous session's queue may survive into it.
    _clearWatchQueue();
    await _loadWatchQueue();
    notifyListeners();
  }

  Future<void> loginWithApiKey(String key) async {
    _assertServerAllowed();
    final value = key.trim();
    final check = ApiClient(
      baseUrl: proxyUrl,
      apiKey: value,
      client: httpClient,
    );
    await check.get('/history', {'page': 1, 'page_size': 1});
    await _clearCredentials(notify: false);
    apiKey = value;
    await SecureStore.write('active_api_key', value);
    await SecureStore.delete('active_token');
    await _prefs.remove(_kApiKey);
    _client = null;
    try {
      await _loadSession();
    } catch (_) {
      // The profile is optional in API-key mode.
    }
    await _rememberCurrentAccount();
    await _loadWatchQueue();
    notifyListeners();
  }

  Future<void> refresh() async {
    if (token == null) return;
    try {
      await _loadSession();
      await _rememberCurrentAccount();
    } on ApiException catch (e) {
      sessionError = e.message;
      if (e.isUnauthorized) await _clearCredentials(notify: false);
    } catch (e) {
      sessionError = friendlyError(e);
    }
    notifyListeners();
  }

  String? _seerrAccount;
  SeerrSession? _seerr;
  bool _seerrReadFailed = false;
  bool get seerrReadFailed =>
      _seerrAccount == currentAccountKey && _seerrReadFailed;
  SeerrSession? get seerr =>
      isLoggedIn && currentAccountKey == _seerrAccount ? _seerr : null;

  Future<void> _restoreSeerr() async {
    final account = currentAccountKey;
    if (!isLoggedIn || account == _seerrAccount) return;
    SeerrSession? session;
    var failed = false;
    try {
      session = await SeerrSession.load(account);
    } catch (_) {
      // A locked or corrupt keychain must not reroute a request to Scrob.
      failed = true;
    }
    if (account != currentAccountKey || _seerrAccount == account) return;
    _seerrAccount = account;
    _seerrReadFailed = failed;
    _seerr = session;
  }

  Future<void> setSeerr(String account, SeerrSession? session) async {
    if (!isLoggedIn || currentAccountKey != account) {
      throw const SeerrError('Scrob account changed. Please try again.');
    }
    final previous = seerr;
    final saved = session == null
        ? await SecureStore.delete(SeerrSession.key(account))
        : await session.save(account);
    if (!saved) {
      throw const SeerrError('Secure storage unavailable. Try again.');
    }
    if (previous != null && previous != session) unawaited(previous.logout());
    if (currentAccountKey != account) return;
    _seerrAccount = account;
    _seerrReadFailed = false;
    _seerr = session;
    notifyListeners();
  }

  Future<void> logout() async {
    final session = seerr;
    if (session != null || seerrReadFailed) {
      await SecureStore.delete(SeerrSession.key(currentAccountKey));
      if (session != null) unawaited(session.logout());
    }
    await _forgetCurrentAccount();
    await _clearCachedSession();
    await _clearCredentials(keepWatchQueue: false);
  }

  Future<void> addAccount() async {
    await _rememberCurrentAccount();
    await _clearCredentials();
  }

  Future<void> switchAccount(SavedAccount account) async {
    if (account.key == currentAccountKey) return;
    final previousServer = server;
    final previousToken = token;
    final previousApiKey = apiKey;
    final previousMe = me;
    final previousSettings = settings;
    final previousCache = _apiCache;
    final previousWatched = Set<int>.of(_watchedMovieIds);
    final nextToken =
        await SecureStore.read(_accountTokenKey(account.key)) ?? account.token;
    final nextApiKey =
        await SecureStore.read(_accountApiKeyKey(account.key)) ??
        account.apiKey;
    if ((nextToken == null || nextToken.isEmpty) &&
        (nextApiKey == null || nextApiKey.isEmpty)) {
      throw ApiException(0, tr("Could not switch account: no saved sign-in"));
    }

    await _persistWatchQueue();
    _clearCredentialsInMemory();
    server = normalizeOrigin(account.server);
    token = nextToken != null && nextToken.isNotEmpty ? nextToken : null;
    apiKey = nextApiKey != null && nextApiKey.isNotEmpty ? nextApiKey : null;
    final switchingToApiKey = token == null && apiKey != null;
    _apiCache = ApiCache(_prefs, currentAccountKey);
    _client = null;
    await _prefs.setString(_kServer, server);
    await SecureStore.write('active_token', token);
    await SecureStore.write('active_api_key', apiKey);
    try {
      _assertServerAllowed();
      if (switchingToApiKey) {
        // /auth/me refuses API keys, so validate the key the same way login
        // does: a one-row history read. The profile stays optional.
        await client.get('/history', {'page': 1, 'page_size': 1});
        me = null;
        settings = null;
        try {
          await _loadSession();
        } catch (_) {
          // The profile is optional in API-key mode.
        }
      } else {
        await _loadSession();
      }
      await _rememberCurrentAccount();
      // The old account's reminders must not survive into the new session.
      await _clearAccountReminders();
      await _loadWatchQueue();
      notifyListeners();
    } catch (e) {
      server = previousServer;
      token = previousToken;
      apiKey = previousApiKey;
      me = previousMe;
      settings = previousSettings;
      _apiCache = previousCache;
      _watchedMovieIds
        ..clear()
        ..addAll(previousWatched);
      _client = null;
      await _prefs.setString(_kServer, server);
      await SecureStore.write('active_token', previousToken);
      await SecureStore.write('active_api_key', previousApiKey);
      await _restoreSeerr();
      await _loadWatchQueue();
      notifyListeners();
      rethrow;
    }
  }

  /// Resets in-memory session fields without touching SecureStore or prefs,
  /// used when switching accounts (the caller writes the next credentials).
  /// The response cache is kept so a failed switch can restore it untouched.
  void _clearCredentialsInMemory() {
    _seerrAccount = null;
    _seerr = null;
    token = null;
    apiKey = null;
    me = null;
    settings = null;
    sessionError = null;
    _client = null;
    _followingListId = null;
    _followingItems = null;
    _watchedMovieIds.clear();
    _clearWatchQueue();
  }

  Future<void> _rememberCurrentAccount() async {
    final hasToken = token != null && token!.isNotEmpty;
    final hasApiKey = apiKey != null && apiKey!.isNotEmpty;
    if (!hasServer || (!hasToken && !hasApiKey)) return;
    await _restoreSeerr();
    final account = SavedAccount(
      server: server,
      name: displayName,
      userId: userId,
      token: token,
      apiKey: apiKey,
      avatarUrl: me?.s('avatar_url'),
      // The saved row must carry the running identity: only a token session
      // with a user id is addressed by that id; API-key and profile-less
      // sessions persist their digest identity so the row always matches
      // currentAccountKey and stays findable after the secrets are dropped.
      accountId: hasToken && userId != null ? null : currentAccountKey,
    );
    final next = [..._accounts];
    // One entry per identity: replace the stored row (and any old secrets it
    // may still carry) rather than appending a duplicate.
    next.removeWhere((item) => item.key == account.key);
    next.add(account.withoutSecrets());
    _accounts = next;
    _apiCache = ApiCache(_prefs, currentAccountKey);
    await _prefs.setString(accountsKey, SavedAccount.encode(_accounts));
    await SecureStore.write(_accountTokenKey(account.key), token);
    // A token session never uses an API key; do not park a stale one under
    // the user-id account where another start might pick it up.
    if (token != null && token!.isNotEmpty) {
      await SecureStore.delete(_accountApiKeyKey(account.key));
    } else {
      await SecureStore.write(_accountApiKeyKey(account.key), apiKey);
    }
  }

  Future<void> _forgetCurrentAccount() async {
    final current = currentAccountKey;
    final next = _accounts.where((account) => account.key != current).toList();
    if (next.length == _accounts.length) return;
    await SecureStore.delete(_accountTokenKey(current));
    await SecureStore.delete(_accountApiKeyKey(current));
    _accounts = next;
    await _prefs.setString(accountsKey, SavedAccount.encode(next));
  }

  Future<void> _clearCredentials({
    bool notify = true,
    bool keepWatchQueue = true,
  }) async {
    if (keepWatchQueue) {
      await _persistWatchQueue();
    } else {
      await _prefs.remove(_watchQueueKey);
    }
    _seerrAccount = null;
    _seerr = null;
    token = null;
    apiKey = null;
    me = null;
    settings = null;
    sessionError = null;
    _client = null;
    _followingListId = null;
    _followingItems = null;
    await SecureStore.delete('active_token');
    await SecureStore.delete('active_api_key');
    await _prefs.remove(_kToken);
    await _prefs.remove(_kApiKey);
    _watchedMovieIds.clear();
    _clearWatchQueue();
    _clearGetCache();
    await _clearAccountReminders();
    if (notify) notifyListeners();
  }

  /// Account-bound calendar reminders belong to the session that created
  /// them. Drop the native entries, alarms, posted notifications and the
  /// cached calendar, and forget the sync state so the next account pushes
  /// immediately instead of being treated as unchanged. Notification settings
  /// (enabled, lead time, categories) are kept.
  Future<void> _clearAccountReminders() async {
    resetCalendarNotificationSync();
    if (_prefs.containsKey(_kNotificationCalendarCache)) {
      await _prefs.remove(_kNotificationCalendarCache);
    }
    await CalendarNotifications.clearEntries();
  }

  Future<void> setServer(String value) async {
    final next = normalizeOrigin(value);
    if (next.isEmpty || next == server) return;
    if (isCleartextBlocked(next)) {
      throw ApiException(
        0,
        insecureServerHint(next) ?? tr("HTTPS is required for this server."),
      );
    }
    await _clearCredentials(notify: false);
    server = next;
    await _prefs.setString(_kServer, next);
    notifyListeners();
  }

  Future<void> setTvmazeDiscovery(bool value) async {
    tvmazeDiscovery = value;
    await _prefs.setBool(_kTvmazeDiscovery, value);
    notifyListeners();
  }

  Future<void> setShowLibraryTab(bool value) async {
    showLibraryTab = value;
    await _prefs.setBool(_kShowLibrary, value);
    notifyListeners();
  }

  Future<void> setCalendarDays(int value) async {
    calendarDays = value.clamp(1, 90).toInt();
    await _prefs.setInt(_kCalendarDays, calendarDays);
    notifyListeners();
  }

  bool isMovieWatched(int tmdbId) => _watchedMovieIds.contains(tmdbId);

  List<QueuedWatch> get watchQueue => List.unmodifiable(_watchQueue);
  List<QueuedWatch> get watchSending => List.unmodifiable(_watchSending);
  int get watchPendingCount => _watchQueue.length + _watchSending.length;

  /// Queued watches the server refused for good (400/422, or still not found
  /// after several attempts). They are out of the queue; the screen shows one
  /// notice until the user dismisses it or queues them again.
  final List<QueuedWatch> _rejectedWatches = [];
  List<QueuedWatch> get rejectedWatches => List.unmodifiable(_rejectedWatches);

  /// The single message for a batch that dropped [count] rejected watches, or
  /// null when nothing was rejected.
  static String? watchRejectedMessage(int count) {
    if (count <= 0) return null;
    if (count == 1) {
      return tr("A queued watch was rejected by the server and removed.");
    }
    return tr("{0} queued watches were rejected by the server and removed.", [
      count,
    ]);
  }

  /// Hides the notice about rejected watches and forgets them.
  void dismissRejectedWatches() {
    if (_rejectedWatches.isEmpty) return;
    _rejectedWatches.clear();
    notifyListeners();
  }

  /// Queues the watches the server rejected earlier again, from scratch
  /// (their not-found attempts restart). Returns how many were queued.
  int retryRejectedWatches() {
    if (_rejectedWatches.isEmpty) return 0;
    final actions = List<QueuedWatch>.of(_rejectedWatches);
    _rejectedWatches.clear();
    var queued = 0;
    for (final action in actions) {
      if (_enqueueWatch(
        QueuedWatch(key: action.key, label: action.label, body: action.body),
      )) {
        queued++;
      }
    }
    notifyListeners();
    return queued;
  }

  String get _watchQueueKey => '$_kWatchQueuePrefix$currentAccountKey';

  String _watchQueueKeyFor(String accountKey) =>
      '$_kWatchQueuePrefix$accountKey';

  /// Optimistically queues one watched episode/movie. The first queue item
  /// starts a 5-second idle timer; each later item restarts it. The queue is
  /// persisted per account so a force-close cannot lose it.
  bool queueWatch(Map<String, dynamic> media) {
    final key = watchKeyFor(media);
    final body = watchBodyFor(media);
    if (key == null || body == null) return false;
    return _enqueueWatch(
      QueuedWatch(
        key: key,
        label: watchLabelFor(media),
        // The tap is the play time. Without it the server would stamp the
        // play when the queue finally flushes, possibly much later.
        body: {...body, 'watched_at': watchTimestamp(DateTime.now())},
      ),
    );
  }

  bool _enqueueWatch(QueuedWatch action) {
    // An item already queued or being sent is left alone; it is already on
    // its way, which is a success for the caller.
    if (_watchQueue.any((queued) => queued.key == action.key) ||
        _watchSending.any((queued) => queued.key == action.key)) {
      return true;
    }
    _watchQueue.add(action);
    HapticFeedback.selectionClick();
    unawaited(_persistWatchQueue());
    _scheduleWatchFlush();
    notifyListeners();
    return true;
  }

  /// Removes a not-yet-sent watch from the queue (the Undo path). Returns
  /// false when it is no longer queued, i.e. it is already being sent or has
  /// been synced, so the caller can say so instead of pretending it worked.
  bool unqueueWatch(String key) {
    final index = _watchQueue.indexWhere((action) => action.key == key);
    if (index < 0) return false;
    _watchQueue.removeAt(index);
    HapticFeedback.lightImpact();
    unawaited(_persistWatchQueue());
    if (_watchQueue.isEmpty) {
      _watchTimer?.cancel();
      _watchTimer = null;
      watchFlushAt = null;
    }
    notifyListeners();
    return true;
  }

  Future<void> _persistWatchQueue({String? accountKey}) async {
    final target = accountKey ?? currentAccountKey;
    final all = <QueuedWatch>[..._watchSending, ..._watchQueue];
    final key = _watchQueueKeyFor(target);
    if (all.isEmpty) {
      await _prefs.remove(key);
      return;
    }
    await _prefs.setString(
      key,
      jsonEncode([for (final action in all) action.toJson()]),
    );
  }

  /// Reloads the stored queue of the current account after a session refresh
  /// or a reload. Items that are already queued or being sent stay where they
  /// are: they are newer than anything in storage, which may be behind an
  /// in-flight flush. Only stored items with a key not currently in memory are
  /// added, keeping the stored order.
  Future<void> _loadWatchQueue() async {
    final live = <String>{
      for (final action in _watchSending) action.key,
      for (final action in _watchQueue) action.key,
    };
    final stored = _readQueueFor(currentAccountKey);
    if (watchSyncing) {
      // The live queue and its sync flags belong to the running flush. A
      // finished item may still sit in the stored batch until its removal is
      // written; never merge it back either.
      live.addAll(_watchFlushFinished);
      _watchQueue.addAll(mergeStoredWatchQueue(stored, skipKeys: live));
      if (_watchQueue.isNotEmpty) {
        // The flush may finish with the queue listed in its own batch; make
        // sure anything merged in is sent again rather than left idle.
        _scheduleWatchFlush();
      }
      return;
    }
    // No flush is running: keep the items already queued in memory (they
    // are newer than storage) and only add the stored ones that are missing,
    // in their stored order. Account changes clear the queue first, so the
    // stored queue read here always belongs to the current account.
    _watchTimer?.cancel();
    _watchTimer = null;
    _queueGeneration++;
    watchSyncing = false;
    watchSyncError = null;
    _watchQueue.addAll(mergeStoredWatchQueue(stored, skipKeys: live));
    if (_watchQueue.isNotEmpty) _scheduleWatchFlush();
  }

  List<QueuedWatch> _readQueueFor(String accountKey) {
    final raw = _prefs.getString(_watchQueueKeyFor(accountKey));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final actions = <QueuedWatch>[];
      for (final item in asMaps(jsonDecode(raw))) {
        final action = QueuedWatch.fromJson(item);
        if (action != null) actions.add(action);
      }
      return actions;
    } catch (_) {
      // A corrupt queue should not block startup.
      return const [];
    }
  }

  Duration _nextWatchRetryDelay() {
    final exponent = _watchRetryAttempt.clamp(0, 6);
    _watchRetryAttempt++;
    final seconds = (5 * (1 << exponent)).clamp(5, 300);
    return Duration(seconds: seconds);
  }

  void _scheduleWatchFlush({Duration delay = watchFlushDelay}) {
    _watchTimer?.cancel();
    watchFlushAt = DateTime.now().add(delay);
    _watchTimer = Timer(delay, () {
      unawaited(flushWatchQueue());
    });
  }

  Future<void> flushWatchQueue() async {
    if (watchSyncing) return;
    _watchTimer?.cancel();
    _watchTimer = null;
    watchFlushAt = null;
    if (_watchQueue.isEmpty) {
      notifyListeners();
      return;
    }
    // Everything about the batch is pinned to the account that owns it: the
    // account key, the client (so its credentials cannot change mid-batch) and
    // the generation that marks the current queue/sync state.
    final epoch = currentAccountKey;
    final batchClient = client;
    final generation = ++_queueGeneration;
    final batch = List<QueuedWatch>.of(_watchQueue);
    _watchQueue.clear();
    _watchSending.addAll(batch);
    watchSyncing = true;
    watchSyncError = null;
    _watchFlushFinished.clear();
    notifyListeners();
    // The whole batch is stored under its owner before the first request, so
    // a flush that loses the live state can later only remove what it sent.
    final storedBatch = _persistWatchQueue(accountKey: epoch);

    final failed = <QueuedWatch>[];
    final sentActions = <QueuedWatch>[];
    final rejectedActions = <QueuedWatch>[];
    var sent = 0;
    // Rewrites storage without an item that is no longer pending, but only
    // while this flush still owns the queue: a late flush never writes here.
    void dropStored() {
      unawaited(
        storedBatch.then((_) async {
          if (generation != _queueGeneration) return;
          if (currentAccountKey != epoch) return;
          await _persistWatchQueue(accountKey: epoch);
        }),
      );
    }

    // An item this flush is done with (sent, already recorded or rejected):
    // stops being pending at once and waits only for storage to catch up.
    void finish(QueuedWatch action) {
      _watchSending.remove(action);
      _watchFlushFinished.add(action.key);
      dropStored();
      notifyListeners();
    }

    for (var i = 0; i < batch.length; i++) {
      if (generation != _queueGeneration || currentAccountKey != epoch) {
        // The account changed between items: stop and leave the rest to the
        // owner's stored queue below.
        failed.addAll(batch.sublist(i));
        break;
      }
      final action = batch[i];
      try {
        await batchClient.post('/history', action.body);
        sent++;
        sentActions.add(action);
        if (generation == _queueGeneration) finish(action);
      } catch (e) {
        if (isDuplicateWatch(e)) {
          // The play is already recorded at this time (409 duplicate_watch):
          // the item is done, not rejected, so it is removed without a notice.
          sentActions.add(action);
          if (generation == _queueGeneration) finish(action);
          continue;
        }
        if (isPermanentWatchRejection(e)) {
          // The request itself is invalid, so the item is dropped on its own
          // and the rest of the queue keeps going.
          rejectedActions.add(action);
          if (generation == _queueGeneration) finish(action);
          continue;
        }
        if (isWatchNotFound(e)) {
          // A 404 can be a temporary lookup or network failure in disguise:
          // keep the item and try it again with the next backoff, moving on
          // to the other items meanwhile. Only after several 404s is it
          // dropped as rejected.
          final attempts = action.notFoundAttempts + 1;
          if (attempts >= maxWatchNotFoundAttempts) {
            rejectedActions.add(action);
            if (generation == _queueGeneration) finish(action);
            continue;
          }
          if (generation == _queueGeneration) watchSyncError = friendlyError(e);
          failed.add(action.withNotFoundAttempts(attempts));
          continue;
        }
        if (generation == _queueGeneration) watchSyncError = friendlyError(e);
        failed.addAll(batch.sublist(i));
        break;
      }
    }

    if (generation != _queueGeneration || currentAccountKey != epoch) {
      // The queue and sync flags now belong to someone else: never touch
      // them. The whole batch was stored when the flush started, so this late
      // flush only removes what it sent, already recorded or abandoned from
      // the owner's stored queue. When the live session is that same account
      // again (switched away and back), also drop them from the live queue.
      final gone = [...sentActions, ...rejectedActions];
      await _persistQueueAfterFlush(epoch, gone);
      if (currentAccountKey == epoch) {
        await _removeSentFromLiveQueue(gone);
      }
      // A newer flush owns the finished set now; only clear it when none runs.
      if (!watchSyncing) _watchFlushFinished.clear();
      return;
    }

    if (rejectedActions.isNotEmpty) {
      _rejectedWatches.addAll(rejectedActions);
      bumpHistory();
    }
    _watchFlushFinished.clear();
    _watchSending.clear();
    watchSyncing = false;
    lastWatchBatch = batch;
    lastWatchSyncAt = DateTime.now();
    _watchQueue.insertAll(0, failed);
    if (_watchQueue.isNotEmpty) {
      if (failed.isNotEmpty) {
        _scheduleWatchFlush(delay: _nextWatchRetryDelay());
      } else {
        _watchRetryAttempt = 0;
        _scheduleWatchFlush();
      }
    } else {
      _watchRetryAttempt = 0;
    }
    await _persistWatchQueue();
    notifyListeners();
    if (sent > 0) bumpHistory();
  }

  /// Drops [sent] from the stored queue of [accountKey] after a flush that no
  /// longer owns the live state. The whole batch was already written to
  /// storage when the flush started, so a late flush only ever REMOVES what
  /// it sent: the stored queue stays what it is otherwise. Nothing derived
  /// from the live session is ever added back, so an item a newer flush has
  /// already sent (account A -> B -> A) cannot return, and an account that
  /// logged out is not recreated.
  Future<void> _persistQueueAfterFlush(
    String accountKey,
    List<QueuedWatch> sent,
  ) async {
    final sentKeys = {for (final action in sent) action.key};
    if (sentKeys.isEmpty) return;
    final key = _watchQueueKeyFor(accountKey);
    final remaining = [
      for (final action in _readQueueFor(accountKey))
        if (!sentKeys.contains(action.key)) action,
    ];
    if (remaining.isEmpty) {
      await _prefs.remove(key);
      return;
    }
    await _prefs.setString(
      key,
      jsonEncode([for (final action in remaining) action.toJson()]),
    );
  }

  /// The account switched away and back while the old flush was in flight,
  /// so the live queue belongs to that same account again: drop anything the
  /// old flush sent after the reload may have put back in memory.
  Future<void> _removeSentFromLiveQueue(List<QueuedWatch> sent) async {
    if (sent.isEmpty) return;
    final sentKeys = {for (final action in sent) action.key};
    final before = _watchQueue.length;
    _watchQueue.removeWhere((action) => sentKeys.contains(action.key));
    if (_watchQueue.length != before) {
      await _persistWatchQueue();
      notifyListeners();
    }
  }

  void _clearWatchQueue() {
    _watchTimer?.cancel();
    _watchTimer = null;
    _queueGeneration++;
    _watchQueue.clear();
    _watchSending.clear();
    _watchFlushFinished.clear();
    _rejectedWatches.clear();
    lastWatchBatch = const [];
    watchFlushAt = null;
    lastWatchSyncAt = null;
    watchSyncError = null;
    watchSyncing = false;
    _watchRetryAttempt = 0;
  }

  /// Flush pending watches when the app returns to the foreground.
  Future<void> resumeWatchQueue() async {
    if (_watchQueue.isEmpty || watchSyncing) return;
    await flushWatchQueue();
  }

  void noteMovieWatched(int tmdbId, bool watched) {
    if (watched) {
      _watchedMovieIds.add(tmdbId);
    } else {
      _watchedMovieIds.remove(tmdbId);
    }
  }

  Future<bool> setCalendarNotifications(bool enabled) async {
    calendarNotifications = enabled;
    await _prefs.setBool(_kCalendarNotifications, enabled);
    var granted = false;
    try {
      granted = await CalendarNotifications.setEnabled(enabled);
    } catch (error) {
      CalendarNotificationDebugLog.add(
        'settings',
        'setEnabled failed: $error',
        level: 'ERROR',
      );
    }
    if (enabled) {
      // Schedule whatever is already stored immediately, without waiting for
      // the next six-hour background refresh.
      await CalendarNotifications.reschedule();
    }
    notifyListeners();
    return granted;
  }

  /// Time of day used for releases that only have a date. Default 09:00.
  Future<void> setCalendarNotificationMinutes(int minutes) async {
    final value = minutes.clamp(0, 24 * 60 - 1).toInt();
    calendarNotificationMinutes = value;
    await _prefs.setInt(_kNotificationMinutes, value);
    await CalendarNotifications.reschedule();
    notifyListeners();
  }

  /// When on, the background worker asks TVmaze for exact episode air times.
  Future<void> setNotifyShows(bool enabled) async {
    notifyShows = enabled;
    await _prefs.setBool(_kNotifyShows, enabled);
    await CalendarNotifications.reschedule();
    notifyListeners();
  }

  Future<void> setNotifyMovies(bool enabled) async {
    notifyMovies = enabled;
    await _prefs.setBool(_kNotifyMovies, enabled);
    await CalendarNotifications.reschedule();
    notifyListeners();
  }

  Future<void> setCalendarExactTimes(bool enabled) async {
    calendarExactTimes = enabled;
    await _prefs.setBool(_kNotificationExact, enabled);
    await CalendarNotifications.reschedule();
    if (enabled) await CalendarNotifications.runSyncNow();
    notifyListeners();
  }

  Future<void> setAccent(String id) async {
    accentId = accentById(id).id;
    applyAccent(accentId);
    await _prefs.setString(accentPrefKey, accentId);
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    if (!const ['system', 'en', 'fr'].contains(code)) return;
    languageCode = code;
    AppStrings.languageCode = AppStrings.resolve(
      code,
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
    await _prefs.setString(_kLanguage, code);
    await CalendarNotifications.setLanguage(code);
    notifyListeners();
  }

  Future<void> setFont(String id) async {
    fontId = appFontById(id).id;
    _applyAlloFont();
    await _prefs.setString(_kFontId, fontId);
    notifyListeners();
  }

  /// The three Allo axes, only meaningful while Allo is the chosen family.
  /// [save] is false while a slider is being dragged, so the preview follows
  /// the finger without writing prefs on every frame.
  Future<void> setAlloFont(AlloFont value, {bool save = true}) async {
    alloFont = value;
    _applyAlloFont();
    notifyListeners();
    if (save) await _persistAlloFont();
  }

  /// Back to the look Scrobr ships: body weight, roundness 10, optical 10.
  Future<void> resetAlloFont() => setAlloFont(defaultAlloFont);

  void _loadAlloFont() {
    final raw = _prefs.getString(_kAlloFont);
    if (raw == null || raw.isEmpty) return;
    final parts = raw.split('|');
    if (parts.length != 3) return;
    final weight = int.tryParse(parts[0]);
    final roundness = int.tryParse(parts[1]);
    final optical = int.tryParse(parts[2]);
    if (weight == null || roundness == null || optical == null) return;
    alloFont = AlloFont(
      weight: weight.clamp(100, 900).toInt(),
      roundness: roundness.clamp(0, 100).toInt(),
      optical: optical.clamp(9, 32).toInt(),
    );
  }

  Future<void> _persistAlloFont() async {
    await _prefs.setString(_kAlloFont, alloFont.signature);
  }

  void _applyAlloFont() {
    currentAlloFont = alloFont;
    alloFontActive = fontId == 'allo';
  }

  Future<void> setTimeZone(String? id) async {
    timeZoneId = AppTime.isValidZone(id) ? id : null;
    AppTime.initialize(timeZoneId);
    if (timeZoneId == null) {
      await _prefs.remove(_kTimeZone);
    } else {
      await _prefs.setString(_kTimeZone, timeZoneId!);
    }
    notifyListeners();
  }

  void _loadHomeShortcuts() {
    final raw = _prefs.getString(_kHomeShortcuts);
    if (raw == null || raw.isEmpty) return;
    try {
      final data = asMap(jsonDecode(raw));
      homeShortcutOrder = normalizeHomeShortcutOrder(data['order']);
      hiddenHomeShortcuts = normalizeHiddenHomeShortcuts(data['hidden']);
    } catch (_) {
      // Keep the defaults if a stored value is malformed.
    }
  }

  String? listSortFor(int listId) => _prefs.getString(_listSortKey(listId));

  Future<void> setListSortFor(int listId, String sortId) async {
    await _prefs.setString(_listSortKey(listId), sortId);
  }

  String _listSortKey(int listId) =>
      'scrobr_list_sort:${server}|${userId ?? 'anon'}:$listId';

  Future<void> saveHomeShortcuts(List<String> order, Set<String> hidden) async {
    homeShortcutOrder = normalizeHomeShortcutOrder(order);
    hiddenHomeShortcuts = normalizeHiddenHomeShortcuts(hidden);
    await _prefs.setString(
      _kHomeShortcuts,
      jsonEncode({
        'order': homeShortcutOrder,
        'hidden': hiddenHomeShortcuts.toList(),
      }),
    );
    notifyListeners();
  }

  Future<void> setSolidAccent(String? id) async {
    accentSolidId = id == null ? null : accentById(id).id;
    applySolidAccent(accentSolidId);
    if (accentSolidId == null) {
      await _prefs.remove(accentSolidPrefKey);
    } else {
      await _prefs.setString(accentSolidPrefKey, accentSolidId!);
    }
    notifyListeners();
  }

  int? _followingListId;
  List<Map<String, dynamic>>? _followingItems;
  Future<bool>? _renewingSession;

  bool _isFollowingList(Map<String, dynamic> list) =>
      (list.s('description') ?? '').contains(_kFollowingMarker);

  String get _followingListKey => '$_kFollowingListIdPrefix$currentAccountKey';
  String get _followingMirrorKey =>
      '$_kFollowingMirrorPrefix$currentAccountKey';

  Future<void> _migrateLegacyFollowingPrefs() async {
    final legacyId = _prefs.getInt(_kLegacyFollowingListId);
    if (legacyId != null && !_prefs.containsKey(_followingListKey)) {
      await _prefs.setInt(_followingListKey, legacyId);
      await _prefs.remove(_kLegacyFollowingListId);
    }
    final legacyMirror = _prefs.getString(_kLegacyFollowingMirror);
    if (legacyMirror != null &&
        legacyMirror.isNotEmpty &&
        !_prefs.containsKey(_followingMirrorKey)) {
      await _prefs.setString(_followingMirrorKey, legacyMirror);
      await _prefs.remove(_kLegacyFollowingMirror);
    }
  }

  Future<int> ensureFollowingList() async {
    if (_followingListId != null) return _followingListId!;

    final stored = _prefs.getInt(_followingListKey);
    if (stored != null && await _useFollowingList(stored)) {
      return stored;
    }

    final lists = asMap(await get('/lists')).maps('lists');
    for (final list in lists) {
      if (!_isFollowingList(list)) continue;
      final id = list.i('id');
      if (id != null && await _useFollowingList(id)) return id;
    }

    final created = asMap(
      await post('/lists', {
        'name': kFollowingListName,
        'description': _kFollowingMarker,
        'privacy_level': 'private',
      }),
    );
    final id = created.i('id');
    if (id == null) {
      throw ApiException(0, tr("Could not create the Following list"));
    }
    _followingListId = id;
    await _prefs.setInt(_followingListKey, id);
    bumpLists();
    await _restoreFollowingMirror(id);
    return id;
  }

  Future<void> _restoreFollowingMirror(int id) async {
    final raw =
        _prefs.getString(_followingMirrorKey) ??
        _prefs.getString(_kLegacyFollowingMirror);
    if (raw == null || raw.isEmpty) return;
    try {
      for (final media in asMaps(jsonDecode(raw))) {
        final tmdbId = media.i('tmdb_id');
        final type = media.s('type');
        if (tmdbId == null || type == null) continue;
        try {
          await post('/lists/$id/items', {
            'tmdb_id': tmdbId,
            'media_type': type,
          });
        } catch (_) {
          // One stale item must not block the rest of the restore.
        }
      }
    } catch (_) {
      // Ignore a corrupt mirror; the list itself is still usable.
    }
  }

  Future<bool> _useFollowingList(int id) async {
    try {
      final list = asMap(await get('/lists/$id'));
      if (list.i('id') == null) return false;
      if (list.s('privacy_level') != 'private') {
        await patch('/lists/$id', {
          'name': list.s('name'),
          'description': list.s('description'),
          'privacy_level': 'private',
        });
        bumpLists();
      }
      _followingListId = id;
      await _prefs.setInt(_followingListKey, id);
      return true;
    } on ApiException catch (e) {
      if (e.status == 404) return false;
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> followingItems({
    bool refresh = false,
  }) async {
    if (!refresh && _followingItems != null) return _followingItems!;
    final id = await ensureFollowingList();
    try {
      final list = asMap(await get('/lists/$id'));
      final items = list.maps('items');
      _followingItems = items;
      final media = items.map((item) => asMap(item['media'])).toList();
      await _prefs.setString(_followingMirrorKey, jsonEncode(media));
      return items;
    } catch (_) {
      final raw =
          _prefs.getString(_followingMirrorKey) ??
          _prefs.getString(_kLegacyFollowingMirror);
      if (raw != null && raw.isNotEmpty) {
        try {
          return asMaps(jsonDecode(raw))
              .map((media) => <String, dynamic>{'media': media})
              .toList();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<bool> isFollowing(String type, int tmdbId) async {
    final items = await followingItems();
    return items.any((item) {
      final media = asMap(item['media']);
      return media.s('type') == type && media.i('tmdb_id') == tmdbId;
    });
  }

  Future<bool> toggleFollowing(String type, int tmdbId) async {
    final listId = await ensureFollowingList();
    final items = await followingItems(refresh: true);
    Map<String, dynamic>? existing;
    for (final item in items) {
      final media = asMap(item['media']);
      if (media.s('type') == type && media.i('tmdb_id') == tmdbId) {
        existing = item;
        break;
      }
    }

    if (existing != null) {
      final itemId = existing.i('id');
      if (itemId != null) {
        await delete('/lists/$listId/items/$itemId');
      }
    } else {
      await post('/lists/$listId/items', {
        'tmdb_id': tmdbId,
        'media_type': type,
      });
    }

    _followingItems = null;
    bumpFollowing();
    bumpLists();
    final updated = await followingItems(refresh: true);
    return updated.any((item) {
      final media = asMap(item['media']);
      return media.s('type') == type && media.i('tmdb_id') == tmdbId;
    });
  }

  /// Checks that the URL points at a live Scrob API before it is saved.
  static Future<String> verifyServer(String value) async {
    final origin = normalizeOrigin(value);
    if (origin.isEmpty) {
      throw ApiException(0, tr("Enter your server URL"));
    }
    if (isCleartextBlocked(origin)) {
      throw ApiException(
        0,
        insecureServerHint(origin) ?? tr("HTTPS is required for this server."),
      );
    }
    final api = ApiClient(baseUrl: '$origin/api/proxy');
    Map<String, dynamic> data;
    try {
      data = asMap(await api.get('/auth/has-users'));
    } on ApiException catch (e) {
      if (e.status == 401 || e.status == 404) {
        throw ApiException(
          e.status,
          tr("No Scrob server found at {0}", [origin]),
        );
      }
      throw ApiException(
        e.status,
        tr("Could not connect to {0}: {1}", [origin, e.message]),
      );
    } catch (_) {
      throw ApiException(0, tr("Could not connect to {0}", [origin]));
    }
    if (!data.containsKey('has_users')) {
      throw ApiException(0, tr("That URL is not a Scrob server."));
    }
    return origin;
  }

  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    final key = '$path|${query == null ? '' : jsonEncode(query)}';
    final accountKey = currentAccountKey;
    final cache = _apiCache;
    if (cacheTtl != null) {
      final hit = cache.lookup(key, cacheTtl);
      if (hit != null) return hit.data;
    }
    final data = await _guard(() => client.get(path, query));
    // A response that lands after an account change belongs to the previous
    // account: never store it in the new account's cache. (A same-account
    // cache object that was rebuilt meanwhile is harmless: it maps to the
    // same persisted rows.)
    if (cacheTtl != null && currentAccountKey == accountKey) {
      await cache.store(key, data);
    }
    return data;
  }

  void _clearGetCache() => _apiCache.clear();

  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final result = await _guard(() => client.post(path, body, query));
    _clearGetCache();
    return result;
  }

  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final result = await _guard(() => client.patch(path, body, query));
    _clearGetCache();
    return result;
  }

  Future<dynamic> put(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final result = await _guard(() => client.put(path, body, query));
    _clearGetCache();
    return result;
  }

  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    final result = await _guard(() => client.delete(path, query));
    _clearGetCache();
    return result;
  }

  Future<Uint8List> getBytes(
    String path, [
    Map<String, dynamic>? query,
  ]) async => await _guard(() => client.getBytes(path, query)) as Uint8List;

  Future<dynamic> postMultipart(
    String path, {
    required String field,
    required Uint8List bytes,
    required String filename,
    Map<String, String> fields = const {},
    String? mimeType,
  }) => _guard(
    () => client.postMultipart(
      path,
      field: field,
      bytes: bytes,
      filename: filename,
      fields: fields,
      mimeType: mimeType,
    ),
  );

  Future<bool> _renewSession() {
    final existing = _renewingSession;
    if (existing != null) return existing;
    final future = _doRenewSession();
    _renewingSession = future;
    future.whenComplete(() {
      if (identical(_renewingSession, future)) _renewingSession = null;
    });
    return future;
  }

  Future<bool> _doRenewSession() async {
    if (token == null || token!.isEmpty) return false;
    try {
      final oldClient =
          _client ??
          ApiClient(
            baseUrl: proxyUrl,
            token: token,
            apiKey: apiKey,
            client: httpClient,
          );
      final next = await renewSessionToken(oldClient);
      if (next == null) return false;
      token = next;
      _client = ApiClient(baseUrl: proxyUrl, token: next, client: httpClient);
      await SecureStore.write('active_token', next);
      await _rememberCurrentAccount();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// A 401 from one route does not prove the whole session is gone (a route
  /// can be permission-gated or an API key can be limited). Confirm against
  /// `/auth/me` before wiping credentials and the pending watch queue.
  Future<bool> _sessionIsInvalid() async {
    if (token == null || token!.isEmpty) return false;
    try {
      await client.get('/auth/me');
      return false;
    } on ApiException catch (error) {
      return error.isUnauthorized;
    } catch (_) {
      // A network failure is not evidence that the session expired.
      return false;
    }
  }

  Future<dynamic> _guard(Future<dynamic> Function() request) async {
    try {
      return await request();
    } on ApiException catch (e) {
      if (e.isUnauthorized && token != null) {
        final renewed = await _renewSession();
        if (renewed) {
          try {
            return await request();
          } on ApiException catch (retryError) {
            if (retryError.isUnauthorized && await _sessionIsInvalid()) {
              await _clearCredentials();
            }
            rethrow;
          }
        }
        if (await _sessionIsInvalid()) {
          await _clearCredentials();
        }
      }
      rethrow;
    }
  }

  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    try {
      return await get(path, query, cacheTtl);
    } catch (_) {
      return null;
    }
  }

  Future<void> updateSettings(Map<String, dynamic> patch) async {
    final result = await this.patch('/auth/settings', patch);
    settings = asMap(result);
    notifyListeners();
  }

  Future<void> updateProfile(Map<String, dynamic> patch) async {
    await this.patch('/profile/me', patch);
    await refresh();
  }

  int avatarVersion = 0;
  int historyRevision = 0;
  int followingRevision = 0;
  int listRevision = 0;

  void bumpHistory() {
    historyRevision++;
    _clearGetCache();
    notifyListeners();
  }

  void bumpFollowing() {
    followingRevision++;
    _clearGetCache();
    notifyListeners();
  }

  void bumpLists() {
    listRevision++;
    _clearGetCache();
    notifyListeners();
  }

  void bumpAvatar() {
    avatarVersion++;
    notifyListeners();
  }

  late final ImageUrls _imageUrls = ImageUrls(
    proxyUrl: () => proxyUrl,
    token: () => token,
    apiKey: () => apiKey,
    avatarVersion: () => avatarVersion,
    hasServer: () => hasServer,
    gateKey: ApiClient.proxyGateKey,
  );

  String? imageUrl(String? path, {String size = 'w500'}) =>
      _imageUrls.url(path, size: size);

  String? directImageUrl(String? url) => _imageUrls.directUrl(url);

  Map<String, String>? imageHeaders(String? url) => _imageUrls.headers(url);
}

class ScrobScope extends InheritedNotifier<AppState> {
  const ScrobScope({
    required AppState super.notifier,
    required super.child,
    super.key,
  });

  /// Rebuilds the caller when any app state changes. Use in `build`.
  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ScrobScope>();
    assert(scope != null, 'ScrobScope is missing above this widget');
    return scope!.notifier!;
  }

  /// Reads the current state without subscribing the caller. Use in tap
  /// handlers, timers and one-shot async work to avoid needless rebuilds.
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<ScrobScope>();
    assert(scope != null, 'ScrobScope is missing above this widget');
    return scope!.notifier!;
  }
}
