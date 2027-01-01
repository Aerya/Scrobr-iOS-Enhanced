import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/seerrng.dart';
import 'package:scrobr/screens/movie_screen.dart';
import 'package:scrobr/screens/settings_screen.dart';
import 'package:scrobr/screens/show_screen.dart';

const server = 'https://example.org/seerr';

class Fixture {
  bool listed = false;
  bool expired = false;
  bool requested = false;
  final List<http.Request> writes = [];
  late final http.Client client = MockClient((r) async {
    expect(r.followRedirects, isFalse);
    expect(r.headers.containsKey('Authorization'), isFalse);
    expect(r.headers.containsKey('X-Api-Key'), isFalse);
    expect(r.url.toString(), startsWith('$server/api/v1/'));
    final path = r.url.path.split('/api/v1/').last;
    if (path == 'settings/public') {
      return http.Response(
        '{}',
        200,
        headers: {
          'set-cookie': '_csrf=abc; HttpOnly; Path=/,XSRF-TOKEN=a%2Bb; Path=/',
        },
      );
    }
    if (r.method != 'GET') expect(r.headers['X-XSRF-TOKEN'], 'a+b');
    if (path == 'auth/local' || path == 'auth/jellyfin') {
      expect(jsonDecode(r.body), {
        (path == 'auth/local' ? 'email' : 'username'): 'test',
        'password': 'secret',
      });
      expect(r.headers['Cookie'], contains('_csrf=abc'));
      return http.Response(
        '{}',
        200,
        headers: {
          'set-cookie': 'other=ignored; Expires=Wed, 25 Feb 2032 06:00:00 GMT, connect.sid=s%3Avalue; HttpOnly; Secure',
        },
      );
    }
    expect(r.headers['Cookie'], contains('connect.sid=s%3Avalue'));
    expect(r.headers['Cookie'], isNot(contains('ignored')));
    if (path == 'auth/me') {
      return http.Response('{"id":7,"displayName":"Alice"}', 200);
    }
    if (expired) return http.Response('{}', 401);
    if (r.method == 'GET') {
      expect(path, anyOf('movie/12', 'tv/12'));
      return http.Response(
        jsonEncode({
          'id': 12,
          'onUserWatchlist': listed,
          'name': 'Demo TV',
          'title': 'Demo movie',
          'externalIds': {'tvdbId': 45},
          'mediaInfo': {
            'status': requested ? 2 : 1,
            'seasons': [
              {'seasonNumber': 1, 'status': 5},
            ],
            'requests': [
              {
                'status': 1,
                'seasons': [
                  {'seasonNumber': 3},
                ],
              },
            ],
          },
          'seasons': [
            for (int i = 0; i < 5; i++) {'seasonNumber': i, 'episodeCount': 2},
          ],
        }),
        200,
      );
    }
    writes.add(r);
    switch (path) {
      case 'watchlist':
        listed = true;
      case 'watchlist/12':
        expect(r.method, 'DELETE');
        listed = false;
        return http.Response('', 204);
      case 'request':
        requested = true;
      case 'auth/logout':
        return http.Response('{}', 200);
      default:
        fail(path);
    }
    return http.Response('{"id":17}', 201);
  });
  Future<SeerrSession> login({bool local = false}) => SeerrSession.login(
    '$server/api/v1/',
    'test',
    'secret',
    local: local,
    transport: client,
  );
}

class TestApp extends AppState {
  TestApp(http.Client client)
    : super(initialServer: 'https://scrob.test', httpClient: client) {
    token = 'scrob-token';
    me = {'id': 1};
  }
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => {
    'title': 'Demo',
    'tmdb_id': 12,
    'request_enabled': true,
    'type': 'movie',
  };
  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => <String, dynamic>{};
  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async => fail('Unexpected Scrob POST to $path');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.dw.scrobr/secure');
  final store = <String, String>{};
  setUp(() {
    store.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map;
          final key = args['key'] as String;
          if (call.method == 'get') return store[key];
          if (call.method == 'set') store[key] = args['value'] as String;
          if (call.method == 'remove') store.remove(key);
          return null;
        });
  });
  test('Available and partially available titles respect season status', () {
    final movie = SeerrTitle(12, false, {
      'mediaInfo': {'status': 5},
    });
    expect(movie.label, 'Available');
    expect(movie.canRequest, isFalse);
    final show = SeerrTitle(13, true, {
      'mediaInfo': {
        'status': 4,
        'seasons': [
          {'seasonNumber': 1, 'status': 5},
          {'seasonNumber': 2, 'status': 4},
        ],
      },
      'seasons': [
        {'seasonNumber': 1},
        {'seasonNumber': 2},
        {'seasonNumber': 3, 'episodeCount': 0},
      ],
    });
    expect(show.label, 'Partially available');
    expect(show.availableChoices, [2]);
  });

  test('Rejects credentials in URLs, insecure servers and redirects', () async {
    for (final url in [
      'http://example.org',
      'https://me:pass@example.org',
      'https://example.org?k=key',
      'https://example.org/#x',
    ]) {
      expect(() => seerrBase(url), throwsA(isA<SeerrError>()));
    }
    var count = 0;
    await expectLater(
      SeerrSession.login(
        server,
        'u',
        'p',
        local: true,
        transport: MockClient((r) async {
          count++;
          expect(r.followRedirects, false);
          return http.Response(
            '',
            307,
            headers: {'location': 'https://other.example'},
          );
        }),
      ),
      throwsA(isA<SeerrError>()),
    );
    expect(count, 1);
  });
  test(
    'Session uses Keychain per Scrob profile without storing the password',
    () async {
      final api = Fixture();
      final app = TestApp(api.client);
      final first = app.currentAccountKey;
      final session = await api.login(local: true);
      await app.setSeerr(first, session);
      expect(store.values.single, isNot(contains('secret')));
      expect((await SeerrSession.load(first))?.userId, 7);
      app.me = {'id': 2};
      expect(app.seerr, isNull);
      expect(await SeerrSession.load(app.currentAccountKey), isNull);
      await expectLater(
        app.setSeerr(first, session),
        throwsA(isA<SeerrError>()),
      );
      app.me = {'id': 1};
      await app.setSeerr(first, null);
      expect(store, isEmpty);
      expect(app.seerr, isNull);
    },
  );
  testWidgets('Sign in from settings and return to server requests', (
    tester,
  ) async {
    final api = Fixture();
    final app = TestApp(api.client);
    await tester.pumpWidget(
      ScrobScope(
        notifier: app,
        child: MaterialApp(home: const SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'seerrng');
    await tester.pumpAndSettle();
    await tester.tap(find.text('SeerrNG'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), server);
    await tester.enterText(fields.at(1), 'test');
    await tester.enterText(fields.at(2), 'secret');
    await tester.tap(find.text('Connect SeerrNG'));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    await tester.tap(find.text('Disconnect SeerrNG'));
    await tester.pumpAndSettle();
    expect(app.seerr, isNull);
    expect(find.text('Connect SeerrNG'), findsOneWidget);
  });
  for (final tv in [false, true]) {
    testWidgets(
      'Direct ${tv ? "series" : "movie"} actions and status, no Scrob fallback',
      (tester) async {
        tester.view.physicalSize = const Size(1170, 2532);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final api = Fixture();
        final app = TestApp(api.client);
        await app.setSeerr(app.currentAccountKey, await api.login());
        await tester.pumpWidget(
          ScrobScope(
            notifier: app,
            child: MaterialApp(
              home: tv
                  ? const ShowScreen(tmdbId: 12)
                  : const MovieScreen(tmdbId: 12),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> tap(String label) async {
          final target = find.text(label);
          expect(target, findsOneWidget);
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        final type = tv ? 'tv' : 'movie';
        await tap('Add to watchlist');
        expect(jsonDecode(api.writes.last.body), {
          'mediaType': type,
          'tmdbId': 12,
          'title': tv ? 'Demo TV' : 'Demo movie',
        });
        expect(find.textContaining('On your watchlist'), findsOneWidget);
        await tap('Remove from watchlist');
        expect(
          api.writes.last.url.toString(),
          '$server/api/v1/watchlist/12?mediaType=$type',
        );
        await tap('Request');
        if (tv) {
          expect(find.text('Season 0'), findsNothing);
          expect(find.text('Season 1'), findsNothing);
          expect(find.text('Season 3'), findsNothing);
          await tap('Season 2');
        }
        await tap('Send request');
        expect(api.writes.length, 3);
        expect(jsonDecode(api.writes.last.body), {
          'mediaType': type,
          'mediaId': 12,
          if (tv) ...{
            'seasons': [2],
            'tvdbId': 45,
          },
        });
        expect(find.text('Pending approval'), findsOneWidget);
        api.expired = true;
        await tap('Add to watchlist');
        expect(find.text('SeerrNG settings'), findsOneWidget);
        expect(find.text('Request'), findsNothing);
      },
    );
  }
}
