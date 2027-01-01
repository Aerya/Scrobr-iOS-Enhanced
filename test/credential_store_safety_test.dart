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
const _token = 'jwt-token-abcdef-secret';

/// In-memory stand-in for Android's EncryptedSharedPreferences. The native
/// store throws PlatformException when the keystore is locked.
class FakeSecureStore {
  final Map<String, String> values = {};
  bool failReads = false;
  bool failWrites = false;

  Future<Object?> handle(MethodCall call) async {
    final args = Map<String, dynamic>.from(call.arguments as Map);
    final key = args['key'] as String;
    switch (call.method) {
      case 'get':
        if (failReads) {
          throw PlatformException(code: 'locked', message: 'Keystore locked');
        }
        return values[key];
      case 'set':
        if (failWrites) {
          throw PlatformException(code: 'locked', message: 'Keystore locked');
        }
        values[key] = args['value'] as String;
        return null;
      case 'remove':
        values.remove(key);
        return null;
    }
    return null;
  }
}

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

  test('a locked keystore keeps legacy rows for the next start', () async {
    final accounts = jsonEncode([
      {'server': _server, 'name': 'Alice', 'user_id': 7},
      {'server': _server, 'name': 'API key 1'},
    ]);
    await setUpChannels({
      'scrobr_server': _server,
      'scrobr_accounts': accounts,
    });
    secure.values['account_token:$_server|Alice'] = _token;
    secure.values['account_api_key:$_server|API key 1'] = _apiKey;
    secure.failReads = true;

    final first = AppState(initialServer: _server, httpClient: fakeScrob());
    addTearDown(first.dispose);
    await first.init();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(accountsKey), accounts);
    expect(secure.values['account_token:$_server|Alice'], _token);
    expect(secure.values['account_api_key:$_server|API key 1'], _apiKey);
    for (final account in first.accounts) {
      expect(account.accountId, isNull);
      expect(account.key, isNot('$_server|'));
    }

    secure.failReads = false;
    final second = AppState(initialServer: _server, httpClient: fakeScrob());
    addTearDown(second.dispose);
    await second.init();

    final keyId = accountIdentity(server: _server, apiKey: _apiKey);
    expect(second.accounts, hasLength(2));
    expect(second.accounts[0].key, '$_server|7');
    expect(second.accounts[1].key, keyId);
    expect(secure.values['account_token:$_server|7'], _token);
    expect(secure.values['account_api_key:$keyId'], _apiKey);
    expect(secure.values.containsKey('account_token:$_server|Alice'), isFalse);
    expect(
      secure.values.containsKey('account_api_key:$_server|API key 1'),
      isFalse,
    );
  });

  test('a failed write keeps the old SecureStore entry', () async {
    final accounts = jsonEncode([
      {'server': _server, 'name': 'API key 1'},
    ]);
    await setUpChannels({
      'scrobr_server': _server,
      'scrobr_accounts': accounts,
    });
    secure.values['account_api_key:$_server|API key 1'] = _apiKey;
    secure.failWrites = true;

    final state = AppState(initialServer: _server, httpClient: fakeScrob());
    addTearDown(state.dispose);
    await state.init();

    final keyId = accountIdentity(server: _server, apiKey: _apiKey);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(accountsKey), accounts);
    expect(secure.values['account_api_key:$_server|API key 1'], _apiKey);
    expect(secure.values.containsKey('account_api_key:$keyId'), isFalse);
    expect(state.accounts.single.key, '$_server|API key 1');

    secure.failWrites = false;
    final again = AppState(initialServer: _server, httpClient: fakeScrob());
    addTearDown(again.dispose);
    await again.init();
    expect(again.accounts.single.key, keyId);
    expect(secure.values['account_api_key:$keyId'], _apiKey);
    expect(
      secure.values.containsKey('account_api_key:$_server|API key 1'),
      isFalse,
    );
  });

  test('a no-token session with a user id matches its saved row', () async {
    await setUpChannels({'scrobr_server': _server});
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/auth/me')) {
        return http.Response(jsonEncode({'id': 7, 'username': 'alice'}), 200);
      }
      if (path.endsWith('/auth/settings')) {
        return http.Response('{}', 200);
      }
      if (path.endsWith('/history')) {
        return http.Response(jsonEncode({'items': []}), 200);
      }
      return http.Response('{}', 200);
    });
    final state = AppState(initialServer: _server, httpClient: client);
    addTearDown(state.dispose);
    await state.init();
    await state.loginWithApiKey(_apiKey);

    expect(state.token, isNull);
    expect(state.apiKey, _apiKey);
    expect(state.userId, 7);
    expect(state.currentAccountKey, isNot('$_server|7'));
    expect(state.accounts.single.key, state.currentAccountKey);
    expect(state.accounts.single.accountId, state.currentAccountKey);
    final prefs = await SharedPreferences.getInstance();
    final decoded = SavedAccount.decode(prefs.getString(accountsKey));
    expect(decoded.single.key, state.currentAccountKey);
  });
}

MockClient fakeScrob() =>
    MockClient((_) async => http.Response(jsonEncode({}), 200));
