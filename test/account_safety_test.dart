import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scrobr/core/accounts.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = 'https://scrob.example';
const _apiKey = 'scrob-key-1234567890-supersecret';
const _otherKey = 'scrob-key-0987654321-othersecret';
const _token = 'jwt-token-abcdef-secret';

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

  Future<void> setUpChannels(Map<String, Object> initialPrefs) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    secure = FakeSecureStore();
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/secure'),
      secure.handle,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/notifications'),
      (call) async => null,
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
      },
    );
  });
}
