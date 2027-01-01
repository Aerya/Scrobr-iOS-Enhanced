import 'dart:async';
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

  test('items queued while a flush is in flight stay stored', () async {
    await setUpChannels({'scrobr_server': _server});
    final started = Completer<void>();
    final release = Completer<void>();
    var postStarted = false;
    final client = MockClient.streaming((request, bodyStream) async {
      await bodyStream.drain<void>();
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        if (!postStarted) {
          postStarted = true;
          started.complete();
          await release.future;
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode(true))),
          200,
        );
      }
      if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(jsonEncode({'detail': 'Not authenticated'})),
          ),
          401,
        );
      }
      if (path.endsWith('/lists')) {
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
    final state = AppState(initialServer: _server, httpClient: client);
    addTearDown(state.dispose);
    await state.init();
    await state.loginWithApiKey(_apiKey);
    final idA = state.currentAccountKey;
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    expect(state.queueWatch(_episode(1, 2)), isTrue);
    unawaited(state.flushWatchQueue());
    await started.future;
    await state.addAccount();
    await state.loginWithApiKey(_otherKey);
    final accountA = state.accounts.firstWhere((a) => a.key == idA);
    await state.switchAccount(accountA);
    expect(state.queueWatch(_episode(1, 3)), isTrue);
    await Future<void>.delayed(Duration.zero);
    release.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final prefs = await SharedPreferences.getInstance();
    final stored = (jsonDecode(
      prefs.getString('scrobr_watch_queue:$idA') ?? '[]',
    ) as List).map((entry) => (entry as Map)['key']).toList();
    expect(stored, containsAll(<String>['episode:1:1:2', 'episode:1:1:3']));
    expect(stored, isNot(contains('episode:1:1:1')));
    await state.logout();
  });

  test('a late flush only removes what it sent', () async {
    await setUpChannels({'scrobr_server': _server});
    final started = Completer<void>();
    final release = Completer<void>();
    final posted = <int>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        posted.add((jsonDecode(request.body) as Map)['episode_number'] as int);
        if (posted.length == 1) {
          started.complete();
          await release.future;
        }
        return http.Response(jsonEncode(true), 200);
      }
      if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
        return http.Response(jsonEncode({'detail': 'Not authenticated'}), 401);
      }
      return http.Response(jsonEncode({'items': []}), 200);
    });
    final state = AppState(initialServer: _server, httpClient: client);
    addTearDown(state.dispose);
    await state.init();
    await state.loginWithApiKey(_apiKey);
    final account = state.currentAccountKey;
    // Two watches go out in one flush; the first POST is held open.
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    expect(state.queueWatch(_episode(1, 2)), isTrue);
    unawaited(state.flushWatchQueue());
    await started.future;
    final prefs = await SharedPreferences.getInstance();
    List<String> stored() => (jsonDecode(
      prefs.getString('scrobr_watch_queue:$account') ?? '[]',
    ) as List).map((entry) => (entry as Map)['key'] as String).toList();
    // The whole batch is stored before the first request.
    expect(stored(), ['episode:1:1:1', 'episode:1:1:2']);
    // Another account takes over, then the original account comes back: the
    // reload puts the stored batch back in the live queue while the first
    // flush is still pending. That flush is now stale.
    final otherKey = 'scrob-key-0';
    final otherId = accountIdentity(server: _server, apiKey: otherKey);
    final savedOther = SavedAccount(
      server: _server,
      name: 'Other',
      accountId: otherId,
    );
    secure.values['account_api_key:$otherId'] = otherKey;
    final savedA = state.accounts.firstWhere((a) => a.key == account);
    await state.switchAccount(savedOther);
    await state.switchAccount(savedA);
    // A newer flush sends the whole stored batch, so the server has both.
    await state.flushWatchQueue();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // The newer flush sent the whole batch (1 and 2); the stale flush's
    // first request (1) was recorded earlier.
    expect(posted, [1, 1, 2]);
    expect(stored(), isEmpty);
    // The stale first flush finishes now. It must only remove what it sent:
    // it must not put its unsent episode back into storage or memory.
    release.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(stored(), isEmpty);
    expect(state.watchQueue, isEmpty);
    await state.logout();
  });

  test(
    'a reload during a flush merges stored items without duplicates',
    () async {
      const token = 'jwt-token-abcdef-secret';
      const id = '$_server|7';
      Map<String, Object> item(int episode) => {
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
      await setUpChannels({
        'scrobr_server': _server,
        'scrobr_cached_me:$_server': jsonEncode({'id': 7, 'username': 'alice'}),
        'scrobr_watch_queue:$id': jsonEncode([item(1), item(2), item(3)]),
      });
      secure.values['active_token'] = token;
      final started = Completer<void>();
      final release = Completer<void>();
      var postStarted = false;
      final client = MockClient.streaming((request, bodyStream) async {
        await bodyStream.drain<void>();
        final path = request.url.path;
        if (path.endsWith('/history') && request.method == 'POST') {
          if (!postStarted) {
            postStarted = true;
            started.complete();
            await release.future;
          }
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode(true))),
            200,
          );
        }
        if (path.endsWith('/auth/me')) {
          return http.StreamedResponse(
            Stream.value(
              utf8.encode(jsonEncode({'id': 7, 'username': 'alice'})),
            ),
            200,
          );
        }
        if (path.endsWith('/auth/settings')) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({'time_format_24h': true}))),
            200,
          );
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({'items': []}))),
          200,
        );
      });
      final state = AppState(initialServer: _server, httpClient: client);
      addTearDown(state.dispose);
      await state.init();
      expect(state.watchQueue.map((a) => a.key).toList(), [
        'episode:1:1:1',
        'episode:1:1:2',
        'episode:1:1:3',
      ]);
      unawaited(state.flushWatchQueue());
      await started.future;
      // The startup session refresh reloads the queue while the batch is
      // being sent: the reload must not duplicate what is already in flight
      // or queued.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(state.watchSending.map((a) => a.key).toList(), [
        'episode:1:1:1',
        'episode:1:1:2',
        'episode:1:1:3',
      ]);
      expect(state.watchQueue, isEmpty);
      expect(state.watchPendingCount, 3);
      release.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(state.watchPendingCount, 0);
      expect(state.watchQueue, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('scrobr_watch_queue:$id'), isNull);
      await state.logout();
    },
  );

  test('a late flush does not recreate a logged-out queue', () async {
    await setUpChannels({'scrobr_server': _server});
    final started = Completer<void>();
    final release = Completer<void>();
    var postStarted = false;
    final client = MockClient.streaming((request, bodyStream) async {
      await bodyStream.drain<void>();
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        if (!postStarted) {
          postStarted = true;
          started.complete();
          await release.future;
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode(true))),
          200,
        );
      }
      if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
        return http.StreamedResponse(
          Stream.value(
            utf8.encode(jsonEncode({'detail': 'Not authenticated'})),
          ),
          401,
        );
      }
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'items': []}))),
        200,
      );
    });
    final state = AppState(initialServer: _server, httpClient: client);
    addTearDown(state.dispose);
    await state.init();
    await state.loginWithApiKey(_apiKey);
    final idA = state.currentAccountKey;
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    expect(state.queueWatch(_episode(1, 2)), isTrue);
    unawaited(state.flushWatchQueue());
    await started.future;
    await state.logout();
    release.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('scrobr_watch_queue:$idA'), isNull);
    expect(state.isLoggedIn, isFalse);
  });

  test(
    'switching away during a flush after re-login still sends once',
    () async {
      await setUpChannels({'scrobr_server': _server});
      final started = Completer<void>();
      final release = Completer<void>();
      final posted = <int>[];
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/history') && request.method == 'POST') {
          final episode =
              (jsonDecode(request.body) as Map)['episode_number'] as int;
          posted.add(episode);
          if (posted.length == 1) {
            started.complete();
            await release.future;
          }
          return http.Response(jsonEncode(true), 200);
        }
        if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
          return http.Response(
            jsonEncode({'detail': 'Not authenticated'}),
            401,
          );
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
      // Log out and log back in to the same account within one app session.
      await state.logout();
      await state.loginWithApiKey(_apiKey);
      expect(state.currentAccountKey, idA);
      expect(state.queueWatch(_episode(1, 1)), isTrue);
      expect(state.queueWatch(_episode(1, 2)), isTrue);
      unawaited(state.flushWatchQueue());
      await started.future;
      // Switch to another account while the first item is in flight.
      await state.addAccount();
      await state.loginWithApiKey(_otherKey);
      // The old account's late flush finishes: it must still remove the sent
      // item from A's stored queue, so a later flush does not send it twice.
      release.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final prefs = await SharedPreferences.getInstance();
      final storedA = jsonDecode(
        prefs.getString('scrobr_watch_queue:$idA') ?? '[]',
      ) as List;
      expect(
        storedA.map((entry) => (entry as Map)['key']).toList(),
        isNot(contains('episode:1:1:1')),
      );
      expect(storedA.map((entry) => (entry as Map)['key']).toList(), [
        'episode:1:1:2',
      ]);
      // Back to A and flush the rest: every watch goes out exactly once.
      final accountA = state.accounts.firstWhere((a) => a.key == idA);
      await state.switchAccount(accountA);
      await state.flushWatchQueue();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(posted, [1, 2]);
      await state.logout();
    },
  );
}
