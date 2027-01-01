import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = 'https://scrob.example';
const _apiKey = 'scrob-key-1234567890-supersecret';
const _otherKey = 'scrob-key-0987654321-othersecret';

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

Map<String, dynamic> _episode(int show, int episode) => {
  'type': 'episode',
  'tmdb_id': show * 100 + episode,
  'show_tmdb_id': show,
  'season_number': 1,
  'episode_number': episode,
  'show_title': 'Show $show',
};

Map<String, Object> _item(int episode) => {
  'key': 'episode:1:1:$episode',
  'label': 'Show 1 · S01E0$episode',
  'body': {
    'media_type': 'episode',
    'tmdb_id': 100 + episode,
    'series_tmdb_id': 1,
    'season_number': 1,
    'episode_number': episode,
    'completed': true,
  },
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

  MockClient tokenServer({List<int>? posted}) => MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/history') && request.method == 'POST') {
      posted?.add((jsonDecode(request.body) as Map)['episode_number'] as int);
      return http.Response(jsonEncode(true), 200);
    }
    if (path.endsWith('/auth/me')) {
      return http.Response(jsonEncode({'id': 7, 'username': 'alice'}), 200);
    }
    if (path.endsWith('/auth/settings')) {
      return http.Response(jsonEncode({'time_format_24h': true}), 200);
    }
    return http.Response(jsonEncode({'items': []}), 200);
  });

  test('a cold start with a token session keeps the stored queue after the refresh', () async {
    const token = 'jwt-token-abcdef-secret';
    const id = '$_server|7';
    await setUpChannels({
      'scrobr_server': _server,
      'scrobr_cached_me:$_server': jsonEncode({'id': 7, 'username': 'alice'}),
      'scrobr_watch_queue:$id': jsonEncode([_item(1), _item(2)]),
    });
    secure.values['active_token'] = token;
    final posted = <int>[];
    final state = AppState(
      initialServer: _server,
      httpClient: tokenServer(posted: posted),
    );
    addTearDown(state.dispose);
    await state.init();
    // The startup session refresh re-reads the queue a second time.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.watchQueue.map((a) => a.key).toList(), [
      'episode:1:1:1',
      'episode:1:1:2',
    ]);
    final prefs = await SharedPreferences.getInstance();
    final stored = (jsonDecode(
      prefs.getString('scrobr_watch_queue:$id') ?? '[]',
    ) as List).map((entry) => (entry as Map)['key']).toList();
    expect(stored, ['episode:1:1:1', 'episode:1:1:2']);
    await state.flushWatchQueue();
    expect(posted, [1, 2]);
    expect(state.watchQueue, isEmpty);
    await state.logout();
  });

  test('an item queued after init survives a reload', () async {
    const token = 'jwt-token-abcdef-secret';
    const id = '$_server|7';
    await setUpChannels({
      'scrobr_server': _server,
      'scrobr_cached_me:$_server': jsonEncode({'id': 7, 'username': 'alice'}),
      'scrobr_watch_queue:$id': jsonEncode([_item(1), _item(2)]),
    });
    secure.values['active_token'] = token;
    final state = AppState(initialServer: _server, httpClient: tokenServer());
    addTearDown(state.dispose);
    await state.init();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.queueWatch(_episode(1, 3)), isTrue);
    expect(state.watchQueue, hasLength(3));
    // A reload (another start over the same app state) reads the queue again.
    await state.init();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.watchQueue.map((a) => a.key).toList(), [
      'episode:1:1:1',
      'episode:1:1:2',
      'episode:1:1:3',
    ]);
    await state.logout();
  });

  test('switching accounts shows only the new account queue', () async {
    await setUpChannels({'scrobr_server': _server});
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        return http.Response(jsonEncode(true), 200);
      }
      if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
        return http.Response(jsonEncode({'detail': 'Not authenticated'}), 401);
      }
      if (path.endsWith('/lists')) {
        return http.Response(jsonEncode({'lists': []}), 200);
      }
      return http.Response(jsonEncode({'items': []}), 200);
    });
    final state = AppState(initialServer: _server, httpClient: client);
    addTearDown(state.dispose);
    await state.init();
    await state.loginWithApiKey(_apiKey);
    final idA = state.currentAccountKey;
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    await state.addAccount();
    await state.loginWithApiKey(_otherKey);
    final idB = state.currentAccountKey;
    expect(idB, isNot(idA));
    expect(state.queueWatch(_episode(2, 1)), isTrue);
    // Back to A: only A's item is in the live queue.
    final accountA = state.accounts.firstWhere((a) => a.key == idA);
    await state.switchAccount(accountA);
    expect(state.watchQueue.map((a) => a.key).toList(), ['episode:1:1:1']);
    // To B: only B's item.
    final accountB = state.accounts.firstWhere((a) => a.key == idB);
    await state.switchAccount(accountB);
    expect(state.watchQueue.map((a) => a.key).toList(), ['episode:2:1:1']);
    await state.logout();
  });
}
