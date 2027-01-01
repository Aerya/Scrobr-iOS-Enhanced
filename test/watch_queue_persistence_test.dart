import 'dart:async';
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
}
