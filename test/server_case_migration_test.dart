import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scrobr/core/accounts.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _raw = 'https://Scrob.Example';
const _canonical = 'https://scrob.example';
const _apiKey = 'scrob-key-1234567890-supersecret';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('a stored server with capitals is re-keyed on startup', () async {
    SharedPreferences.setMockInitialValues({});
    final secure = FakeSecureStore();
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/secure'),
      secure.handle,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/notifications'),
      (call) async => null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.dw.scrobr/secure'),
        null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.dw.scrobr/notifications'),
        null,
      );
    });

    final oldId = accountIdentity(server: _raw, apiKey: _apiKey);
    final newId = accountIdentity(server: _canonical, apiKey: _apiKey);
    expect(oldId, isNot(newId));
    final watch = jsonEncode([
      {
        'key': 'movie:9',
        'label': 'Movie',
        'body': {'media_type': 'movie', 'tmdb_id': 9, 'completed': true},
      },
    ]);
    SharedPreferences.setMockInitialValues({
      'scrobr_server': _raw,
      'scrobr_accounts': jsonEncode([
        {'server': _raw, 'name': 'API key', 'account_id': oldId},
      ]),
      'scrobr_cached_me:$_raw': jsonEncode({'id': 7, 'username': 'alice'}),
      'scrobr_cached_settings:$_raw': jsonEncode({'time_format_24h': true}),
      'scrobr_watch_queue:$oldId': watch,
      'scrobr_following_list_id:$oldId': 42,
      'scrobr_following_mirror:$oldId': '[{"tmdb_id":1}]',
      'scrobr_list_sort:$_raw|7:5': 'title',
    });
    secure.values['active_api_key'] = _apiKey;
    secure.values['account_api_key:$oldId'] = _apiKey;

    final state = AppState(
      initialServer: _raw,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(state.dispose);
    await state.init();

    expect(state.server, _canonical);
    expect(state.currentAccountKey, newId);
    expect(state.watchQueue, hasLength(1));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('scrobr_server'), _canonical);
    expect(prefs.getString('scrobr_watch_queue:$newId'), watch);
    expect(prefs.getString('scrobr_watch_queue:$oldId'), isNull);
    expect(prefs.getInt('scrobr_following_list_id:$newId'), 42);
    expect(prefs.getInt('scrobr_following_list_id:$oldId'), isNull);
    expect(
      prefs.getString('scrobr_following_mirror:$newId'),
      '[{"tmdb_id":1}]',
    );
    expect(prefs.getString('scrobr_following_mirror:$oldId'), isNull);
    expect(prefs.getString('scrobr_list_sort:$_canonical|7:5'), 'title');
    expect(prefs.getString('scrobr_list_sort:$_raw|7:5'), isNull);
    expect(
      prefs.getString('scrobr_cached_me:$_canonical'),
      jsonEncode({'id': 7, 'username': 'alice'}),
    );
    expect(prefs.getString('scrobr_cached_me:$_raw'), isNull);
    expect(
      prefs.getString('scrobr_cached_settings:$_canonical'),
      jsonEncode({'time_format_24h': true}),
    );
    expect(prefs.getString('scrobr_cached_settings:$_raw'), isNull);
    final accounts = SavedAccount.decode(prefs.getString(accountsKey));
    expect(accounts.single.server, _canonical);
    expect(accounts.single.accountId, newId);
    expect(accounts.single.key, newId);
    expect(secure.values['account_api_key:$newId'], _apiKey);
    expect(secure.values['active_api_key'], _apiKey);
    expect(secure.values['account_api_key:$oldId'], isNull);
    await state.logout();
  });

  test('a saved account on another server is re-keyed too', () async {
    SharedPreferences.setMockInitialValues({});
    final secure = FakeSecureStore();
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/secure'),
      secure.handle,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.dw.scrobr/notifications'),
      (call) async => null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.dw.scrobr/secure'),
        null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.dw.scrobr/notifications'),
        null,
      );
    });

    const otherRaw = 'https://Other.Example';
    const otherCanonical = 'https://other.example';
    const otherKey = 'scrob-key-0987654321-othersecret';
    final activeId = accountIdentity(server: _canonical, apiKey: _apiKey);
    final otherOldId = accountIdentity(server: otherRaw, apiKey: otherKey);
    final otherNewId = accountIdentity(
      server: otherCanonical,
      apiKey: otherKey,
    );
    final watch = jsonEncode([
      {
        'key': 'movie:9',
        'label': 'Movie',
        'body': {'media_type': 'movie', 'tmdb_id': 9, 'completed': true},
      },
    ]);
    SharedPreferences.setMockInitialValues({
      'scrobr_server': _canonical,
      'scrobr_accounts': jsonEncode([
        {'server': _canonical, 'name': 'API key', 'account_id': activeId},
        {'server': otherRaw, 'name': 'API key', 'account_id': otherOldId},
      ]),
      'scrobr_watch_queue:$otherOldId': watch,
    });
    secure.values['active_api_key'] = _apiKey;
    secure.values['account_api_key:$activeId'] = _apiKey;
    secure.values['account_api_key:$otherOldId'] = otherKey;

    final state = AppState(
      initialServer: _canonical,
      httpClient: MockClient((_) async => http.Response('{}', 200)),
    );
    addTearDown(state.dispose);
    await state.init();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('scrobr_server'), _canonical);
    expect(prefs.getString('scrobr_watch_queue:$otherNewId'), watch);
    expect(prefs.getString('scrobr_watch_queue:$otherOldId'), isNull);
    expect(secure.values['account_api_key:$otherNewId'], otherKey);
    expect(secure.values['account_api_key:$otherOldId'], isNull);
    var rows = SavedAccount.decode(prefs.getString(accountsKey));
    expect(rows.where((a) => a.key == otherNewId), hasLength(1));
    expect(rows.where((a) => a.key == otherOldId), isEmpty);

    final other = state.accounts.firstWhere((a) => a.key == otherNewId);
    await state.switchAccount(other);

    expect(state.server, otherCanonical);
    expect(state.currentAccountKey, otherNewId);
    expect(state.watchQueue, hasLength(1));
    expect(state.watchQueue.single.key, 'movie:9');
    rows = SavedAccount.decode(prefs.getString(accountsKey));
    expect(rows.where((a) => a.key == otherNewId), hasLength(1));
    expect(rows.where((a) => a.key == otherOldId), isEmpty);
    expect(rows, hasLength(2));
    await state.logout();
  });
}
