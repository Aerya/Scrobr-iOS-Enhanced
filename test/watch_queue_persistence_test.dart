import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:scrobr/core/accounts.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/home_screen.dart';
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

  test('a rejected watch is dropped alone and the rest keep going', () async {
    await setUpChannels({'scrobr_server': _server});
    final attempts = <int>[];
    // Episode 1 is invalid (422); the later items must still go.
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map;
        final episode = body['episode_number'] as int;
        attempts.add(episode);
        final rejected = episode == 1;
        return http.Response(
          jsonEncode(rejected ? {'detail': 'Invalid episode'} : true),
          rejected ? 422 : 200,
        );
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
    expect(state.rejectedWatches, isEmpty);
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    expect(state.queueWatch(_episode(1, 2)), isTrue);
    expect(state.queueWatch(_episode(1, 3)), isTrue);
    await state.flushWatchQueue();
    expect(attempts, [1, 2, 3]);
    expect(state.watchQueue, isEmpty);
    expect(state.watchSending, isEmpty);
    expect(state.watchSyncing, isFalse);
    // The rejected item waits in AppState.rejectedWatches, which the screen
    // renders as one notice.
    expect(state.rejectedWatches.map((a) => a.key).toList(), ['episode:1:1:1']);
    expect(AppState.watchRejectedMessage(0), isNull);
    expect(AppState.watchRejectedMessage(1), isNotNull);
    expect(
      AppState.watchRejectedMessage(2),
      '2 queued watches were rejected by the server and removed.',
    );
    // Dismissing hides it and forgets it; it is not queued again.
    state.dismissRejectedWatches();
    expect(state.rejectedWatches, isEmpty);
    expect(state.watchQueue, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('scrobr_watch_queue:${state.currentAccountKey}'),
      isNull,
    );
    await state.logout();
  });

  test('a duplicate_watch 409 counts as recorded and the rest go', () async {
    await setUpChannels({'scrobr_server': _server});
    final attempts = <int>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map;
        final episode = body['episode_number'] as int;
        attempts.add(episode);
        if (episode == 1) {
          return http.Response(
            jsonEncode({
              'detail': {
                'error': 'duplicate_watch',
                'message': 'This looks like a duplicate of an existing watch.',
              },
            }),
            409,
          );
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
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    expect(state.queueWatch(_episode(1, 2)), isTrue);
    await state.flushWatchQueue();
    expect(attempts, [1, 2]);
    expect(state.watchQueue, isEmpty);
    expect(state.watchSending, isEmpty);
    expect(state.watchSyncing, isFalse);
    // Already recorded is not a rejection: no notice, nothing left behind.
    expect(state.rejectedWatches, isEmpty);
    expect(state.watchSyncError, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('scrobr_watch_queue:${state.currentAccountKey}'),
      isNull,
    );
    await state.logout();
  });

  test('temporary failures keep the whole queue in order', () async {
    for (final status in const [401, 403, 408, 429, 500]) {
      await setUpChannels({'scrobr_server': _server});
      final attempted = <int>[];
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/history') && request.method == 'POST') {
          attempted.add(
            (jsonDecode(request.body) as Map)['episode_number'] as int,
          );
          return http.Response(jsonEncode({'detail': 'try later'}), status);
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
      expect(state.queueWatch(_episode(1, 1)), isTrue);
      expect(state.queueWatch(_episode(1, 2)), isTrue);
      expect(state.queueWatch(_episode(1, 3)), isTrue);
      // A fourth item that gets the same temporary answer must not start a
      // second batch behind this one.
      expect(state.queueWatch(_episode(1, 4)), isTrue);
      await state.flushWatchQueue();
      // The first failure stops the batch; nothing is dropped or reordered.
      expect(attempted, [1], reason: 'status $status');
      expect(state.watchQueue.map((a) => a.key).toList(), [
        'episode:1:1:1',
        'episode:1:1:2',
        'episode:1:1:3',
        'episode:1:1:4',
      ], reason: 'status $status');
      expect(
        AppState.watchRejectedMessage(0),
        isNull,
        reason: 'status $status',
      );
      expect(state.watchSyncError, isNotNull, reason: 'status $status');
      await state.logout();
    }
  });

  testWidgets('the rejection notice is shown once and can be dismissed', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RejectedWatchNotice(
            message: 'A queued watch was rejected by the server and removed.',
            onDismiss: () => dismissed++,
          ),
        ),
      ),
    );
    expect(
      find.text('A queued watch was rejected by the server and removed.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Dismiss'));
    expect(dismissed, 1);
  });

  test('a rejected item in a late flush is never added back', () async {
    await setUpChannels({'scrobr_server': _server});
    final started = Completer<void>();
    final release = Completer<void>();
    var posts = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        posts++;
        if (posts == 1) {
          started.complete();
          await release.future;
          return http.Response(jsonEncode({'detail': 'Invalid episode'}), 400);
        }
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
    expect(state.queueWatch(_episode(1, 2)), isTrue);
    unawaited(state.flushWatchQueue());
    await started.future;
    await state.addAccount();
    await state.loginWithApiKey(_otherKey);
    // The same account is active again when its old flush ends with a 400.
    final accountA = state.accounts.firstWhere((a) => a.key == idA);
    await state.switchAccount(accountA);
    release.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final prefs = await SharedPreferences.getInstance();
    final stored = (jsonDecode(
      prefs.getString('scrobr_watch_queue:$idA') ?? '[]',
    ) as List).map((entry) => (entry as Map)['key']).toList();
    expect(stored, ['episode:1:1:2']);
    expect(
      state.watchQueue.map((a) => a.key),
      isNot(contains('episode:1:1:1')),
    );
    await state.logout();
  });

  test('a rejected watch can be queued again by retry, never twice', () async {
    await setUpChannels({'scrobr_server': _server});
    var sent = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        sent++;
        // The first attempt is invalid; the retried one goes through.
        return http.Response(
          jsonEncode(sent == 1 ? {'detail': 'Invalid episode'} : true),
          sent == 1 ? 422 : 200,
        );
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
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    await state.flushWatchQueue();
    expect(state.rejectedWatches.single.key, 'episode:1:1:1');
    expect(state.watchQueue, isEmpty);
    // Retry puts it back and the notice state is cleared.
    expect(state.retryRejectedWatches(), 1);
    expect(state.rejectedWatches, isEmpty);
    expect(state.watchQueue.single.key, 'episode:1:1:1');
    // Queueing the same watch while it is queued again does nothing twice.
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    expect(state.watchQueue, hasLength(1));
    expect(state.retryRejectedWatches(), 0);
    await state.logout();
  });

  test('a 404 keeps the watch, sends the rest and retries later', () async {
    await setUpChannels({'scrobr_server': _server});
    final attempts = <int>[];
    var episodeOneFails = true;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map;
        final episode = body['episode_number'] as int;
        attempts.add(episode);
        if (episode == 1 && episodeOneFails) {
          return http.Response(
            jsonEncode({'detail': 'TMDB Media not found: connection reset'}),
            404,
          );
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
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    expect(state.queueWatch(_episode(1, 2)), isTrue);
    await state.flushWatchQueue();
    // The 404 item is kept for retry, the later item is still sent, and it
    // is not treated as rejected.
    expect(attempts, [1, 2]);
    expect(state.watchQueue.map((a) => a.key).toList(), ['episode:1:1:1']);
    expect(state.watchQueue.single.notFoundAttempts, 1);
    expect(state.rejectedWatches, isEmpty);
    expect(state.watchSyncing, isFalse);
    // A reload keeps the attempt count: the retry resumes from 1.
    final prefs = await SharedPreferences.getInstance();
    final stored = (jsonDecode(
      prefs.getString('scrobr_watch_queue:${state.currentAccountKey}') ?? '[]',
    ) as List).cast<Map>().single;
    expect(stored['not_found_attempts'], 1);
    episodeOneFails = false;
    await state.flushWatchQueue();
    expect(attempts, [1, 2, 1]);
    expect(state.watchQueue, isEmpty);
    expect(state.rejectedWatches, isEmpty);
    await state.logout();
  });

  test('the fifth 404 drops the watch into the rejected list', () async {
    await setUpChannels({'scrobr_server': _server});
    final attempts = <int>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        attempts.add(
          (jsonDecode(request.body) as Map)['episode_number'] as int,
        );
        return http.Response(
          jsonEncode({'detail': 'Episode not found on TMDB'}),
          404,
        );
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
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    for (var attempt = 1; attempt <= 4; attempt++) {
      await state.flushWatchQueue();
      expect(state.watchQueue.single.notFoundAttempts, attempt);
      expect(state.rejectedWatches, isEmpty, reason: 'attempt $attempt');
    }
    await state.flushWatchQueue();
    expect(attempts, [1, 1, 1, 1, 1]);
    expect(state.watchQueue, isEmpty);
    expect(state.rejectedWatches.single.key, 'episode:1:1:1');
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('scrobr_watch_queue:${state.currentAccountKey}'),
      isNull,
    );
    await state.logout();
  });

  test('a 404 count stored by an older version starts from zero', () async {
    final id = accountIdentity(server: _server, apiKey: _apiKey);
    await setUpChannels({
      'scrobr_server': _server,
      'scrobr_watch_queue:$id': jsonEncode([
        {
          'key': 'movie:9',
          'label': 'Old movie',
          'body': {'media_type': 'movie', 'tmdb_id': 9, 'completed': true},
        },
      ]),
    });
    secure.values['active_api_key'] = _apiKey;
    final state = AppState(initialServer: _server);
    addTearDown(state.dispose);
    await state.init();
    expect(state.watchQueue.single.notFoundAttempts, 0);
    await state.logout();
  });

  test('an invalid body 400 is rejected at once', () async {
    await setUpChannels({'scrobr_server': _server});
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        return http.Response(jsonEncode({'detail': 'bad request'}), 400);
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
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    await state.flushWatchQueue();
    expect(state.watchQueue, isEmpty);
    expect(state.rejectedWatches.single.key, 'episode:1:1:1');
    await state.logout();
  });

  test('a queued watch records the tap time in UTC and sends it', () async {
    await setUpChannels({'scrobr_server': _server});
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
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
    final before = DateTime.now().toUtc().subtract(const Duration(seconds: 1));
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    final after = DateTime.now().toUtc().add(const Duration(seconds: 1));
    final queued = state.watchQueue.single;
    final stamp = queued.body['watched_at'] as String?;
    expect(stamp, isNotNull);
    expect(stamp, endsWith('Z'));
    final parsed = DateTime.parse(stamp!);
    expect(parsed.isUtc, isTrue);
    expect(parsed.isBefore(before), isFalse);
    expect(parsed.isAfter(after), isFalse);
    // The time survives a restart: storage holds the same UTC value.
    final prefs = await SharedPreferences.getInstance();
    final stored = (jsonDecode(
      prefs.getString('scrobr_watch_queue:${state.currentAccountKey}') ?? '[]',
    ) as List).cast<Map>().single;
    expect((stored['body'] as Map)['watched_at'], stamp);
    await state.flushWatchQueue();
    expect(sent, hasLength(1));
    expect(sent.single['watched_at'], stamp);
    expect(sent.single['completed'], isTrue);
    await state.logout();
  });

  test('a queue stored by an older version still loads and sends', () async {
    final id = accountIdentity(server: _server, apiKey: _apiKey);
    await setUpChannels({
      'scrobr_server': _server,
      'scrobr_watch_queue:$id': jsonEncode([
        {
          'key': 'movie:9',
          'label': 'Old movie',
          'body': {'media_type': 'movie', 'tmdb_id': 9, 'completed': true},
        },
      ]),
    });
    secure.values['active_api_key'] = _apiKey;
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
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
    expect(state.watchQueue.single.key, 'movie:9');
    expect(state.watchQueue.single.body.containsKey('watched_at'), isFalse);
    await state.flushWatchQueue();
    expect(sent, [
      {'media_type': 'movie', 'tmdb_id': 9, 'completed': true},
    ]);
    expect(state.watchQueue, isEmpty);
    await state.logout();
  });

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

  testWidgets('Home shows the rejected notice, retries, dismisses and clears', (
    tester,
  ) async {
    await setUpChannels({'scrobr_server': _server});
    var posts = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/history') && request.method == 'POST') {
        posts++;
        return http.Response(
          jsonEncode({'detail': 'TMDB Media not found: connection reset'}),
          404,
        );
      }
      if (path.endsWith('/auth/me') || path.endsWith('/auth/settings')) {
        return http.Response(jsonEncode({'detail': 'Not authenticated'}), 401);
      }
      if (path.endsWith('/history/next-up')) {
        return http.Response(jsonEncode({'next_up': []}), 200);
      }
      if (path.endsWith('/history/progress')) {
        return http.Response(jsonEncode({'shows': []}), 200);
      }
      if (path.endsWith('/lists')) {
        return http.Response(jsonEncode({'lists': []}), 200);
      }
      return http.Response(jsonEncode({'items': [], 'results': []}), 200);
    });
    final state = AppState(initialServer: _server, httpClient: client);
    addTearDown(state.dispose);
    await state.init();
    await state.loginWithApiKey(_apiKey);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.queueWatch(_episode(1, 1)), isTrue);
    // The 5 second flush timer fires; the 404 item is retried with backoff.
    for (final seconds in [5, 5, 10, 20, 40]) {
      await tester.pump(Duration(seconds: seconds));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(posts, 5);
    expect(state.rejectedWatches.single.key, 'episode:1:1:1');
    expect(
      find.text('A queued watch was rejected by the server and removed.'),
      findsOneWidget,
    );
    // Retry queues the item again and hides the notice.
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(state.watchQueue.single.key, 'episode:1:1:1');
    expect(state.rejectedWatches, isEmpty);
    expect(
      find.text('A queued watch was rejected by the server and removed.'),
      findsNothing,
    );
    // Wait for the retried item to be rejected again, then dismiss it.
    for (final seconds in [5, 5, 10, 20, 40]) {
      await tester.pump(Duration(seconds: seconds));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(state.rejectedWatches.single.key, 'episode:1:1:1');
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(state.rejectedWatches, isEmpty);
    expect(
      find.text('A queued watch was rejected by the server and removed.'),
      findsNothing,
    );
    // Switching to another account clears the rejected list.
    await state.queueWatch(_episode(1, 2));
    for (final seconds in [5, 5, 10, 20, 40]) {
      await tester.pump(Duration(seconds: seconds));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(state.rejectedWatches, isNotEmpty);
    await state.addAccount();
    await state.loginWithApiKey(_otherKey);
    await tester.pump();
    expect(state.rejectedWatches, isEmpty);
    expect(
      find.text('A queued watch was rejected by the server and removed.'),
      findsNothing,
    );
    await state.logout();
    await tester.pump();
  });
}
