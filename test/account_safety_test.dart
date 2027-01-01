import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scrobr/core/accounts.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/calendar_notification_sync.dart';
import 'package:scrobr/widgets/account_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = 'https://scrob.example';
const _apiKey = 'scrob-key-1234567890-supersecret';
const _otherKey = 'scrob-key-0987654321-othersecret';
const _token = 'jwt-token-abcdef-secret';

/// Records the methods called on the native notifications channel.
class FakeNotifications {
  final calls = <MethodCall>[];

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    if (call.method == 'syncEntries') {
      final entries = ((call.arguments as Map)['entries'] as List?) ?? const [];
      return <String, dynamic>{
        'scheduled': entries.length,
        'total': entries.length,
        'exact': 0,
        'fallback': entries.length,
      };
    }
    if (call.method == 'reschedule') return 0;
    if (call.method == 'permission') return true;
    return null;
  }

  int count(String method) =>
      calls.where((call) => call.method == method).length;
}

/// In-memory stand-in for Android's EncryptedSharedPreferences.
class FakeSecureStore {
  final Map<String, String> values = {};

  Future<Object?> handle(MethodCall call) async {
    final args = Map<String, dynamic>.from(call.arguments as Map);
    final key = args['key'] as String;
    switch (call.method) {
      case 'get':
        return values[key];
      case 'set':
        values[key] = args['value'] as String;
        return null;
      case 'remove':
        values.remove(key);
        return null;
    }
    return null;
  }
}

/// A fake Scrob server. `/auth/me` and `/auth/settings` refuse API keys, as
/// the real server does.
MockClient fakeScrob({
  Map<String, dynamic> Function(http.BaseRequest request)? history,
  Set<String>? validKeys,
}) {
  return MockClient((request) async {
    final path = request.url.path;
    final key = request.headers['X-Api-Key'];
    final hasKey = key != null && key.startsWith('scrob-key');
    if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
      if (hasKey) {
        return http.Response(jsonEncode({'detail': 'Not authenticated'}), 401);
      }
      return http.Response(
        jsonEncode({
          'id': 7,
          'username': 'alice',
          'display_name': 'Alice',
          if (path.endsWith('/settings')) 'time_format_24h': true,
        }),
        200,
      );
    }
    if (path.endsWith('/history') &&
        request.method == 'GET' &&
        validKeys != null &&
        !validKeys.contains(key)) {
      return http.Response(jsonEncode({'detail': 'Invalid API key'}), 401);
    }
    if (path.endsWith('/history') && request.method == 'POST') {
      return http.Response(jsonEncode(history?.call(request) ?? true), 200);
    }
    if (path.endsWith('/history')) {
      return http.Response(jsonEncode({'items': []}), 200);
    }
    if (path.endsWith('/auth/login')) {
      return http.Response(jsonEncode({'access_token': _token}), 200);
    }
    if (path.endsWith('/lists') && request.method == 'GET') {
      return http.Response(jsonEncode({'lists': []}), 200);
    }
    return http.Response(jsonEncode({}), 200);
  });
}

Map<String, dynamic> _episode(int show, int episode) => {
  'type': 'episode',
  'tmdb_id': show * 100 + episode,
  'show_tmdb_id': show,
  'season_number': 1,
  'episode_number': episode,
  'show_title': 'Show $show',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late FakeSecureStore secure;
  late FakeNotifications notifications;

  Future<void> setUpChannels(Map<String, Object> initialPrefs) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    secure = FakeSecureStore();
    notifications = FakeNotifications();
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/secure'),
      secure.handle,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/notifications'),
      notifications.handle,
    );
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/secure'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/notifications'),
      null,
    );
  });

  group('account identity', () {
    test('token sessions use the user id, everything else a key digest', () {
      expect(
        accountIdentity(
          server: _server,
          userId: 7,
          token: _token,
          apiKey: _apiKey,
        ),
        '$_server|7',
      );
      final digestId = accountIdentity(server: _server, apiKey: _apiKey);
      expect(
        digestId,
        matches(RegExp(r'^https://scrob\.example\|key-[0-9a-f]{16}$')),
      );
      expect(digestId.contains(_apiKey), isFalse);
      expect(digestId, accountIdentity(server: _server, token: _apiKey));
      expect(
        accountIdentity(server: _server, apiKey: _otherKey),
        isNot(digestId),
      );
    });

    test('saved API-key accounts persist their digest id, not the key', () {
      const account = SavedAccount(
        server: _server,
        name: 'API key',
        apiKey: _apiKey,
      );
      final expected = accountIdentity(server: _server, apiKey: _apiKey);
      expect(account.key, expected);

      final encoded = SavedAccount.encode([
        account.withoutSecrets().withAccountId(account.key),
      ]);
      expect(encoded.contains(_apiKey), isFalse);
      expect(encoded.contains('api_key'), isFalse);
      expect(SavedAccount.decode(encoded).single.key, expected);
    });
  });

  group('preferences never carry the API key', () {
    Future<void> expectNoKeyInPrefs() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      for (final key in prefs.getKeys()) {
        expect(key.contains(_apiKey), isFalse, reason: key);
        final value = prefs.get(key);
        final text = value is List ? value.join(' ') : '$value';
        expect(text.contains(_apiKey), isFalse, reason: key);
      }
    }

    test(
      'login, queueing, caching and restart leave no key in prefs',
      () async {
        await setUpChannels({'scrobr_server': _server});
        final state = AppState(initialServer: _server, httpClient: fakeScrob());
        addTearDown(state.dispose);
        await state.init();
        await state.loginWithApiKey(_apiKey);

        expect(state.isApiKeyMode, isTrue);
        expect(state.userId, isNull);
        expect(state.me, isNull);
        expect(
          state.currentAccountKey,
          matches(RegExp(r'\|key-[0-9a-f]{16}$')),
        );
        await expectNoKeyInPrefs();

        expect(state.queueWatch(_episode(1, 1)), isTrue);
        await Future<void>.delayed(Duration.zero);
        await state.get('/lists', null, const Duration(minutes: 5));
        await expectNoKeyInPrefs();

        final prefs = await SharedPreferences.getInstance();
        final queueKeys = prefs
            .getKeys()
            .where((key) => key.startsWith('scrobr_watch_queue:'))
            .toList();
        expect(
          queueKeys.single,
          'scrobr_watch_queue:${state.currentAccountKey}',
        );
        final cacheKeys = prefs
            .getKeys()
            .where((key) => key.startsWith('scrobr_get_cache:'))
            .toList();
        expect(cacheKeys, isNotEmpty);
        for (final key in cacheKeys) {
          expect(
            key,
            startsWith('scrobr_get_cache:${state.currentAccountKey}:'),
          );
        }

        // Restart: a fresh state loads the same identity and its queue.
        final restarted = AppState(
          initialServer: _server,
          httpClient: fakeScrob(),
        );
        addTearDown(restarted.dispose);
        await restarted.init();
        expect(restarted.currentAccountKey, state.currentAccountKey);
        expect(restarted.watchQueue, hasLength(1));
        expect(restarted.accounts.single.key, restarted.currentAccountKey);
        // The API key is still in the encrypted store, not in plain prefs.
        expect(secure.values['active_api_key'], _apiKey);
        await expectNoKeyInPrefs();
      },
    );
  });

  group('migration from the old layout', () {
    test(
      'prefs named with the raw key are renamed and cache rows dropped',
      () async {
        final oldId = '$_server|$_apiKey';
        final newId = accountIdentity(server: _server, apiKey: _apiKey);
        final watch = jsonEncode([
          {
            'key': 'movie:9',
            'label': 'Movie',
            'body': {'media_type': 'movie', 'tmdb_id': 9, 'completed': true},
          },
        ]);
        await setUpChannels({
          'scrobr_server': _server,
          'scrob_token': _token,
          'scrobr_accounts': jsonEncode([
            {'server': _server, 'name': 'Alice', 'user_id': 7},
            {'server': _server, 'name': 'API key 1'},
            {'server': _server, 'name': 'API key 2'},
          ]),
          'scrobr_watch_queue:$oldId': watch,
          'scrobr_following_list_id:$oldId': 42,
          'scrobr_following_mirror:$oldId': '[{"tmdb_id":1}]',
          'scrobr_get_cache:$_server|$_token:/lists|{}': '{"at":1,"data":[]}',
          'scrobr_watch_queue:$_server|$_otherKey': watch,
          'scrob_api_key': _otherKey,
        });
        secure.values['account_token:$_server|Alice'] = _token;
        secure.values['account_api_key:$_server|API key 1'] = _apiKey;
        secure.values['account_api_key:$_server|API key 2'] = _otherKey;

        final state = AppState(initialServer: _server, httpClient: fakeScrob());
        addTearDown(state.dispose);
        await state.init();

        final prefs = await SharedPreferences.getInstance();
        // Nothing left in prefs names or contains any credential.
        for (final key in prefs.getKeys()) {
          expect(key.contains(_apiKey), isFalse, reason: key);
          expect(key.contains(_otherKey), isFalse, reason: key);
          expect(key.contains(_token), isFalse, reason: key);
          expect('${prefs.get(key)}'.contains(_apiKey), isFalse, reason: key);
        }
        expect(
          prefs.getKeys().where((k) => k.startsWith('scrobr_get_cache:')),
          isEmpty,
        );

        // Per-account rows moved to the digest identity.
        expect(prefs.getString('scrobr_watch_queue:$newId'), watch);
        expect(prefs.getInt('scrobr_following_list_id:$newId'), 42);
        expect(
          prefs.getString('scrobr_following_mirror:$newId'),
          '[{"tmdb_id":1}]',
        );
        final migratedOtherId = accountIdentity(
          server: _server,
          apiKey: _otherKey,
        );
        expect(prefs.getString('scrobr_watch_queue:$migratedOtherId'), watch);

        // Saved accounts use the digest id and the SecureStore entries moved.
        expect(state.accounts, hasLength(3));
        expect(state.accounts[0].key, '$_server|7');
        expect(state.accounts[1].key, newId);
        expect(state.accounts[2].key, migratedOtherId);
        expect(secure.values['account_token:$_server|7'], _token);
        expect(
          secure.values.containsKey('account_token:$_server|Alice'),
          isFalse,
        );
        expect(secure.values['account_api_key:$newId'], _apiKey);
        expect(secure.values.values.where((v) => v == _apiKey), hasLength(1));
        expect(
          secure.values.containsKey('account_api_key:$_server|API key 1'),
          isFalse,
        );

        // Idempotent: a second start changes nothing once the first start's
        // background session refresh has settled.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await prefs.reload();
        final snapshot = {
          for (final key in prefs.getKeys()) key: '${prefs.get(key)}',
        };
        final secureSnapshot = Map<String, String>.from(secure.values);
        final again = AppState(initialServer: _server, httpClient: fakeScrob());
        addTearDown(again.dispose);
        await again.init();
        await prefs.reload();
        expect({
          for (final key in prefs.getKeys()) key: '${prefs.get(key)}',
        }, snapshot);
        expect(secure.values, secureSnapshot);
      },
    );
  });

  group('API-key sessions do not adopt cached profiles', () {
    test(
      'cached /auth/me and settings are not hydrated into a key session',
      () async {
        await setUpChannels({
          'scrobr_server': _server,
          'scrobr_cached_me:$_server': jsonEncode({
            'id': 7,
            'username': 'alice',
          }),
          'scrobr_cached_settings:$_server': jsonEncode({
            'time_format_24h': true,
          }),
        });
        secure.values['active_api_key'] = _apiKey;

        final state = AppState(initialServer: _server, httpClient: fakeScrob());
        addTearDown(state.dispose);
        await state.init();

        expect(state.isApiKeyMode, isTrue);
        expect(state.me, isNull);
        expect(state.userId, isNull);
        expect(state.settings, isNull);
        expect(state.currentAccountKey, isNot('$_server|7'));

        // The token session still gets its cache on the next start.
        await setUpChannels({
          'scrobr_server': _server,
          'scrobr_cached_me:$_server': jsonEncode({
            'id': 7,
            'username': 'alice',
          }),
        });
        secure.values['active_token'] = _token;
        final tokenState = AppState(
          initialServer: _server,
          httpClient: fakeScrob(),
        );
        addTearDown(tokenState.dispose);
        await tokenState.init();
        expect(tokenState.me?['id'], 7);
        // Let the background session refresh of the token state settle.
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
    );
  });

  group('API-key logout and switching', () {
    Future<AppState> loggedInWithKey(String key) async {
      final state = AppState(
        initialServer: _server,
        httpClient: fakeScrob(validKeys: {_apiKey, _otherKey}),
      );
      addTearDown(state.dispose);
      await state.init();
      await state.loginWithApiKey(key);
      return state;
    }

    test(
      'logging out an API-key session removes the account and its secrets',
      () async {
        await setUpChannels({'scrobr_server': _server});
        final state = await loggedInWithKey(_apiKey);
        final id = state.currentAccountKey;
        expect(state.accounts.map((a) => a.key), contains(id));
        expect(secure.values['account_api_key:$id'], _apiKey);
        expect(secure.values['active_api_key'], _apiKey);

        await state.logout();

        expect(state.isLoggedIn, isFalse);
        expect(state.currentAccountKey, isNot(id));
        final prefs = await SharedPreferences.getInstance();
        expect(
          SavedAccount.decode(prefs.getString(accountsKey))
              .where((a) => a.key == id),
          isEmpty,
        );
        expect(secure.values.containsKey('account_api_key:$id'), isFalse);
        expect(secure.values.containsKey('account_token:$id'), isFalse);
        expect(secure.values.containsKey('active_api_key'), isFalse);
      },
    );

    test(
      'switch to a second API-key account on the same server and back',
      () async {
        await setUpChannels({'scrobr_server': _server});
        final state = await loggedInWithKey(_apiKey);
        final firstId = state.currentAccountKey;
        // Signing in with another key while the first is still saved.
        await state.addAccount();
        await state.loginWithApiKey(_otherKey);
        final secondId = state.currentAccountKey;
        expect(secondId, isNot(firstId));
        expect(state.accounts.map((a) => a.key).toSet(), {firstId, secondId});

        final first = state.accounts.firstWhere((a) => a.key == firstId);
        await state.switchAccount(first);
        expect(state.currentAccountKey, firstId);
        expect(state.apiKey, _apiKey);
        expect(state.userId, isNull);

        final second = state.accounts.firstWhere((a) => a.key == secondId);
        await state.switchAccount(second);
        expect(state.currentAccountKey, secondId);
        expect(state.apiKey, _otherKey);
        expect(state.userId, isNull);
      },
    );

    test(
      'a failed switch restores the previous session and its cache',
      () async {
        await setUpChannels({'scrobr_server': _server});
        // The second key fails the /history validation; after the failed
        // switch the server is made unavailable so only a surviving cache can
        // answer the final /lists read.
        var listsAvailable = true;
        final client = MockClient((request) async {
          final path = request.url.path;
          final key = request.headers['X-Api-Key'];
          if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
            return http.Response(
              jsonEncode({'detail': 'Not authenticated'}),
              401,
            );
          }
          if (path.endsWith('/history')) {
            if (key == _otherKey) {
              return http.Response(jsonEncode({'detail': 'bad key'}), 401);
            }
            return http.Response(jsonEncode({'items': []}), 200);
          }
          if (path.endsWith('/lists')) {
            if (!listsAvailable) {
              return http.Response(jsonEncode({'detail': 'down'}), 500);
            }
            return http.Response(
              jsonEncode({
                'lists': ['first-cache'],
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        });
        final state = AppState(initialServer: _server, httpClient: client);
        addTearDown(state.dispose);
        await state.init();
        await state.loginWithApiKey(_apiKey);
        final firstId = state.currentAccountKey;
        final seeded = await state.get(
          '/lists',
          null,
          const Duration(minutes: 5),
        );
        expect((seeded as Map<String, dynamic>)['lists'], ['first-cache']);
        final secondId = accountIdentity(server: _server, apiKey: _otherKey);
        final before = state.accounts;
        final failing = SavedAccount(
          server: _server,
          name: 'API key',
          accountId: secondId,
        );
        secure.values['account_api_key:$secondId'] = _otherKey;

        await expectLater(
          state.switchAccount(failing),
          throwsA(isA<ApiException>()),
        );
        listsAvailable = false;

        expect(state.currentAccountKey, firstId);
        expect(state.apiKey, _apiKey);
        expect(state.accounts.map((a) => a.key), before.map((a) => a.key));
        expect(secure.values['active_api_key'], _apiKey);
        // The original account's response cache survived the failed switch
        // (the server no longer answers, so a cache miss would throw).
        final hit = await state.get('/lists', null, const Duration(minutes: 5));
        expect((hit as Map<String, dynamic>)['lists'], ['first-cache']);
      },
    );

    test('the account sheet tells two API keys on one server apart', () {
      final first = SavedAccount(
        server: _server,
        name: 'API key',
        accountId: accountIdentity(server: _server, apiKey: _apiKey),
      );
      final second = SavedAccount(
        server: _server,
        name: 'API key',
        accountId: accountIdentity(server: _server, apiKey: _otherKey),
      );
      final user = const SavedAccount(
        server: _server,
        name: 'Alice',
        userId: 7,
      );
      final labels = [
        for (final account in [first, second, user])
          accountSheetSubtitle(account, [first, second, user]),
      ];
      expect(labels[0], isNot(labels[1]));
      expect(labels[0], contains('scrob.example'));
      expect(labels[0], isNot(contains(_apiKey)));
      expect(labels[1], isNot(contains(_otherKey)));
      expect(labels[2], 'scrob.example');
    });
  });

  group('watch flush across an account switch', () {
    test(
      'the old flush stops, returns unsent items and leaves B alone',
      () async {
        await setUpChannels({'scrobr_server': _server});
        // A client whose /history POSTs block until released, recording the
        // credential each one carried.
        final gate = Completer<void>();
        final seen = <String>[];
        final gateKey = Completer<void>();
        late AppState state;
        var firstKey = true;
        final client = MockClient.streaming((request, bodyStream) async {
          await bodyStream.drain<void>();
          final key = request.headers['X-Api-Key'] ?? '';
          if (request.url.path.endsWith('/history') &&
              request.method == 'POST') {
            seen.add(key);
            if (firstKey) {
              firstKey = false;
              gate.complete();
              await gateKey.future;
            }
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode(true))),
              200,
            );
          }
          if (request.url.path.endsWith('/auth/me') ||
              request.url.path.endsWith('/auth/settings')) {
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(jsonEncode({'detail': 'Not authenticated'})),
              ),
              401,
            );
          }
          if (request.url.path.endsWith('/lists')) {
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({'lists': []}))),
              200,
            );
          }
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({'items': []}))),
            200,
          );
        });
        state = AppState(initialServer: _server, httpClient: client);
        addTearDown(state.dispose);
        await state.init();
        await state.loginWithApiKey(_apiKey);
        final idA = state.currentAccountKey;
        // Queue two watches for A.
        expect(state.queueWatch(_episode(1, 1)), isTrue);
        expect(state.queueWatch(_episode(1, 2)), isTrue);
        unawaited(state.flushWatchQueue());
        await gate.future;
        // Mid-flight: switch to a second API-key account (no server real /me).
        await state.addAccount();
        await state.loginWithApiKey(_otherKey);
        final idB = state.currentAccountKey;
        expect(idB, isNot(idA));
        // Queue a watch for B while A's flush is still blocked.
        expect(state.queueWatch(_episode(2, 1)), isTrue);
        final BQueueBefore = state.watchQueue.map((q) => q.key).toList();
        gateKey.complete();
        // Let A's flush finish.
        await Future<void>.delayed(const Duration(milliseconds: 100));

        // Only A's first POST went out, with A's key.
        expect(seen, [_apiKey]);
        // B's queue is intact and B's state was not overwritten.
        expect(state.currentAccountKey, idB);
        expect(state.watchQueue.map((q) => q.key).toList(), BQueueBefore);
        expect(state.watchSyncing, isFalse);
        // A's unsent second item went back to A's stored queue; the sent first
        // item is not there.
        final prefs = await SharedPreferences.getInstance();
        final stored = jsonDecode(
          prefs.getString('scrobr_watch_queue:$idA') ?? '[]',
        ) as List;
        expect(stored.map((e) => (e as Map)['key']).toList(), [
          'episode:1:1:2',
        ]);
      },
    );

    test(
      'a GET response arriving after an account change is not cached',
      () async {
        await setUpChannels({'scrobr_server': _server});
        final gate = Completer<void>();
        final cached = <String>[];
        final client = MockClient.streaming((request, bodyStream) async {
          await bodyStream.drain<void>();
          if (request.url.path.endsWith('/history') &&
              request.method == 'GET') {
            // Only the cached /lists read is slow; the login validation read
            // answers at once.
            if (request.url.queryParameters['slow'] == '1') {
              await gate.future;
              return http.StreamedResponse(
                Stream.value(utf8.encode(jsonEncode({'late': true}))),
                200,
              );
            }
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({'items': []}))),
              200,
            );
          }
          if (request.url.path.endsWith('/lists')) {
            final key = request.headers['X-Api-Key'] ?? '';
            cached.add(key);
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(
                  jsonEncode({
                    'lists': [key],
                  }),
                ),
              ),
              200,
            );
          }
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({'detail': 'no'}))),
            401,
          );
        });
        final state = AppState(initialServer: _server, httpClient: client);
        addTearDown(state.dispose);
        await state.init();
        await state.loginWithApiKey(_apiKey);
        final future = state.get('/lists', null, const Duration(minutes: 5));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // Switch to B before A's response lands.
        await state.addAccount();
        await state.loginWithApiKey(_otherKey);
        gate.complete();
        await future;
        // B has no stale cached entry from A.
        final prefs = await SharedPreferences.getInstance();
        final rows = prefs
            .getKeys()
            .where(
              (k) =>
                  k.startsWith('scrobr_get_cache:${state.currentAccountKey}:'),
            )
            .toList();
        for (final row in rows) {
          expect(prefs.getString(row), isNot(contains('late')));
        }
      },
    );
  });

  group('reminders do not survive the account', () {
    const calendarCache = 'scrobr_notification_calendar_cache';

    Map<String, Object> withReminderSettings() => {
      'scrobr_server': _server,
      'scrobr_calendar_notifications': true,
      'scrobr_notification_minutes': 60,
      'scrobr_notify_shows': false,
      'scrobr_notify_movies': true,
      'scrobr_notification_exact': false,
      calendarCache: '{"calendar":{"entries":[]}}',
    };

    Future<void> expectRemindersClearedButSettingsKept() async {
      final prefs = await SharedPreferences.getInstance();
      expect(notifications.count('clearEntries'), greaterThan(0));
      expect(prefs.getString(calendarCache), isNull);
      expect(prefs.getBool('scrobr_calendar_notifications'), isTrue);
      expect(prefs.getInt('scrobr_notification_minutes'), 60);
      expect(prefs.getBool('scrobr_notify_shows'), isFalse);
      expect(prefs.getBool('scrobr_notify_movies'), isTrue);
      expect(prefs.getBool('scrobr_notification_exact'), isFalse);
    }

    test('logout clears native reminders and the cached calendar', () async {
      await setUpChannels(withReminderSettings());
      secure.values['active_api_key'] = _apiKey;
      final state = AppState(initialServer: _server, httpClient: fakeScrob());
      addTearDown(state.dispose);
      await state.init();
      expect(notifications.count('clearEntries'), 0);

      await state.logout();

      await expectRemindersClearedButSettingsKept();
      expect(state.calendarNotifications, isTrue);
    });

    test(
      'addAccount clears native reminders and the cached calendar',
      () async {
        await setUpChannels(withReminderSettings());
        secure.values['active_api_key'] = _apiKey;
        final state = AppState(initialServer: _server, httpClient: fakeScrob());
        addTearDown(state.dispose);
        await state.init();
        expect(notifications.count('clearEntries'), 0);

        await state.addAccount();

        await expectRemindersClearedButSettingsKept();
      },
    );

    test(
      'a successful switch clears reminders; a failed one keeps them',
      () async {
        await setUpChannels(withReminderSettings());
        final client = fakeScrob(validKeys: {_apiKey, _otherKey});
        final state = AppState(initialServer: _server, httpClient: client);
        addTearDown(state.dispose);
        await state.init();
        await state.loginWithApiKey(_apiKey);
        final firstId = state.currentAccountKey;
        await state.addAccount();
        await state.loginWithApiKey(_otherKey);
        final secondId = state.currentAccountKey;
        expect(secondId, isNot(firstId));
        final clearBefore = notifications.count('clearEntries');
        expect(clearBefore, greaterThan(0));

        final first = state.accounts.firstWhere((a) => a.key == firstId);
        await state.switchAccount(first);
        expect(notifications.count('clearEntries'), clearBefore + 1);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(calendarCache), isNull);

        // A failed switch must not throw away the current account's reminders.
        final bogusId = accountIdentity(server: _server, apiKey: 'bogus-key');
        secure.values['account_api_key:$bogusId'] = 'bogus-key';
        final bogus = SavedAccount(
          server: _server,
          name: 'Broken',
          accountId: bogusId,
        );
        final clearBeforeFailure = notifications.count('clearEntries');
        final beforeFailure = state.currentAccountKey;
        await expectLater(
          state.switchAccount(bogus),
          throwsA(isA<ApiException>()),
        );
        expect(state.currentAccountKey, beforeFailure);
        expect(notifications.count('clearEntries'), clearBeforeFailure);
      },
    );

    test('expired-session credential clearing clears reminders', () async {
      await setUpChannels(withReminderSettings());
      secure.values['active_token'] = _token;
      var expired = false;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/me')) {
          if (expired) {
            return http.Response(jsonEncode({'detail': 'expired'}), 401);
          }
          return http.Response(jsonEncode({'id': 7, 'username': 'alice'}), 200);
        }
        if (path.endsWith('/auth/settings')) {
          return http.Response('{}', 200);
        }
        return http.Response('{}', 200);
      });
      final state = AppState(initialServer: _server, httpClient: client);
      addTearDown(state.dispose);
      await state.init();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifications.count('clearEntries'), 0);

      expired = true;
      await state.refresh();

      await expectRemindersClearedButSettingsKept();
      expect(state.isLoggedIn, isFalse);
    });

    test('an ordinary start and a session renewal clear nothing', () async {
      await setUpChannels({
        'scrobr_server': _server,
        calendarCache: '{"calendar":{"entries":[]}}',
      });
      secure.values['active_token'] = _token;
      const renewed = 'jwt-token-renewed-secret';
      var renewedOnce = false;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/session/renew')) {
          renewedOnce = true;
          return http.Response(
            jsonEncode({'access_token': renewed, 'expires_in': 3600}),
            200,
          );
        }
        if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
          return http.Response(jsonEncode({'id': 7, 'username': 'alice'}), 200);
        }
        if (path.endsWith('/lists')) {
          if (request.headers['Authorization'] == 'Bearer $_token' &&
              !renewedOnce) {
            return http.Response(jsonEncode({'detail': 'expired'}), 401);
          }
          return http.Response(jsonEncode({'lists': []}), 200);
        }
        return http.Response('{}', 200);
      });
      final state = AppState(initialServer: _server, httpClient: client);
      addTearDown(state.dispose);
      await state.init();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifications.count('clearEntries'), 0);

      await state.get('/lists');

      expect(renewedOnce, isTrue);
      expect(state.token, renewed);
      expect(notifications.count('clearEntries'), 0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(calendarCache), isNotNull);
    });

    test(
      'after logout the same account syncs its calendar immediately',
      () async {
        await setUpChannels({'scrobr_server': _server});
        secure.values['active_api_key'] = _apiKey;
        final state = AppState(initialServer: _server, httpClient: fakeScrob());
        addTearDown(state.dispose);
        await state.init();
        state.calendarNotifications = true;

        final day = DateTime.now().add(const Duration(days: 3));
        final date =
            '${day.year.toString().padLeft(4, '0')}-'
            '${day.month.toString().padLeft(2, '0')}-'
            '${day.day.toString().padLeft(2, '0')}';
        final entries = [
          {
            'media_type': 'episode',
            'air_date': date,
            'show_tmdb_id': 100,
            'show_title': 'Show',
            'season_number': 1,
            'episode_number': 1,
            'episode_name': 'Episode',
          },
        ];

        await syncCalendarNotificationsForApp(state, entries: entries);
        expect(notifications.count('syncEntries'), 1);
        // Unchanged and inside the two-minute window: skipped.
        await syncCalendarNotificationsForApp(state, entries: entries);
        expect(notifications.count('syncEntries'), 1);

        await state.logout();
        await state.loginWithApiKey(_apiKey);
        await syncCalendarNotificationsForApp(state, entries: entries);
        // The earlier signature/timestamp were reset, so this account's
        // calendar is pushed again instead of being treated as unchanged.
        expect(notifications.count('syncEntries'), 2);
      },
    );
  });
}
