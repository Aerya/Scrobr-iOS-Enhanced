import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/deep_links.dart';
import 'package:scrobr/main.dart';
import 'package:scrobr/screens/episode_screen.dart';
import 'package:scrobr/screens/movie_screen.dart';
import 'package:scrobr/screens/show_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubState extends AppState {
  final paths = <String>[];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    paths.add(path);
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => <String, dynamic>{};
}

const _channel = MethodChannel('com.dw.scrobr/deeplinks');

void _mockChannels() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in ['secure', 'notifications']) {
    messenger.setMockMethodCallHandler(
      MethodChannel('com.dw.scrobr/$name'),
      (call) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        MethodChannel('com.dw.scrobr/$name'),
        null,
      ),
    );
  }
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
}

_StubState _loggedIn() => _StubState()
  ..server = 'https://scrob.example'
  ..token = 'token'
  ..me = {'id': 1, 'username': 'tester'};

_StubState _signedOut() => _StubState()..server = 'https://scrob.example';

/// What the native side holds as its launch intent: a cold-start answer until
/// consumeLaunch drops it (the native side then answers null).
Object? _launch;
final calls = <String>[];

void _installInitial(Object? answer) {
  _launch = answer;
  calls.clear();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
        calls.add(call.method);
        if (call.method == 'getInitialLink') return _launch;
        if (call.method == 'consumeLaunch') {
          _launch = null;
          return null;
        }
        return null;
      });
}

Future<void> _mount(WidgetTester tester, _StubState state) async {
  addTearDown(state.dispose);
  await tester.pumpWidget(ScrobApp(state: state));
  await tester.pumpAndSettle();
}

Future<void> _sendNewIntent(
  WidgetTester tester,
  Map<String, Object?> target,
) async {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  await messenger.handlePlatformMessage(
    'com.dw.scrobr/deeplinks',
    const StandardMethodCodec().encodeMethodCall(
      MethodCall('notification', target),
    ),
    (_) {},
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final testCase in [
    (
      'movie',
      <String, Object?>{
        'media_type': 'movie',
        'tmdb_id': 603,
        'show_tmdb_id': null,
        'season_number': null,
        'episode_number': null,
      },
    ),
    (
      'episode',
      <String, Object?>{
        'media_type': 'episode',
        'tmdb_id': 99,
        'show_tmdb_id': 1399,
        'season_number': 2,
        'episode_number': 3,
      },
    ),
  ]) {
    testWidgets('cold start on a ${testCase.$1} notification opens its page', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      _mockChannels();
      _installInitial(testCase.$2);
      final state = _loggedIn();
      await _mount(tester, state);
      if (testCase.$1 == 'movie') {
        expect(find.byType(MovieScreen), findsOneWidget);
        final screen = tester.widget<MovieScreen>(find.byType(MovieScreen));
        expect(screen.tmdbId, 603);
      } else {
        expect(find.byType(EpisodeScreen), findsOneWidget);
        final screen = tester.widget<EpisodeScreen>(find.byType(EpisodeScreen));
        expect(screen.showTmdbId, 1399);
        expect(screen.seasonNumber, 2);
        expect(screen.episodeNumber, 3);
      }
    });

    testWidgets(
      'a tap while the app is running opens the ${testCase.$1} page',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        _mockChannels();
        _installInitial(null);
        final state = _loggedIn();
        await _mount(tester, state);
        expect(find.byType(MovieScreen), findsNothing);
        expect(find.byType(EpisodeScreen), findsNothing);
        await _sendNewIntent(tester, testCase.$2);
        if (testCase.$1 == 'movie') {
          expect(find.byType(MovieScreen), findsOneWidget);
        } else {
          expect(find.byType(EpisodeScreen), findsOneWidget);
        }
      },
    );
  }

  testWidgets('the launch intent is consumed once the page is opened', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockChannels();
    _installInitial({
      'media_type': 'movie',
      'tmdb_id': 603,
      'show_tmdb_id': null,
      'season_number': null,
      'episode_number': null,
    });
    final state = _loggedIn();
    await _mount(tester, state);
    expect(find.byType(MovieScreen), findsOneWidget);
    // The native side was told to drop the target right after it was read.
    expect(calls, contains('consumeLaunch'));
    expect(
      calls.indexOf('getInitialLink'),
      lessThan(calls.indexOf('consumeLaunch')),
    );
    // A later read (rotation, engine restart) finds nothing to reopen.
    expect(await DeepLinks.initialTarget(), isNull);
  });

  testWidgets('signed out, the tap is consumed without opening a page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockChannels();
    _installInitial({
      'media_type': 'movie',
      'tmdb_id': 603,
      'show_tmdb_id': null,
      'season_number': null,
      'episode_number': null,
    });
    final state = _signedOut();
    await _mount(tester, state);
    expect(find.byType(MovieScreen), findsNothing);
    expect(calls, contains('consumeLaunch'));
    expect(await DeepLinks.initialTarget(), isNull);
  });

  testWidgets('the launch intent is consumed once the page is opened', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockChannels();
    _installInitial({
      'media_type': 'movie',
      'tmdb_id': 603,
      'show_tmdb_id': null,
      'season_number': null,
      'episode_number': null,
    });
    final state = _loggedIn();
    await _mount(tester, state);
    expect(find.byType(MovieScreen), findsOneWidget);
    // The native side was told to drop the target right after it was read.
    expect(calls, contains('consumeLaunch'));
    expect(
      calls.indexOf('getInitialLink'),
      lessThan(calls.indexOf('consumeLaunch')),
    );
    // A later read (rotation, engine restart) finds nothing to reopen.
    expect(await DeepLinks.initialTarget(), isNull);
  });

  testWidgets('signed out, the tap is consumed without opening a page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockChannels();
    _installInitial({
      'media_type': 'movie',
      'tmdb_id': 603,
      'show_tmdb_id': null,
      'season_number': null,
      'episode_number': null,
    });
    final state = _signedOut();
    await _mount(tester, state);
    expect(find.byType(MovieScreen), findsNothing);
    expect(calls, contains('consumeLaunch'));
    expect(await DeepLinks.initialTarget(), isNull);
  });

  testWidgets('a plain URL still opens its show page', (tester) async {
    SharedPreferences.setMockInitialValues({});
    _mockChannels();
    _installInitial('https://scrob.example/show/456');
    final state = _loggedIn();
    await _mount(tester, state);
    expect(find.byType(ShowScreen), findsOneWidget);
    expect(tester.widget<ShowScreen>(find.byType(ShowScreen)).tmdbId, 456);
  });

  testWidgets('a malformed notification opens the app normally', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockChannels();
    _installInitial({
      'media_type': 'episode',
      'tmdb_id': 'https://evil.example/movie/1',
      'show_tmdb_id': -4,
      'season_number': 1,
      'episode_number': 1,
    });
    final state = _loggedIn();
    await _mount(tester, state);
    expect(find.byType(MovieScreen), findsNothing);
    expect(find.byType(ShowScreen), findsNothing);
    expect(find.byType(EpisodeScreen), findsNothing);
    await _sendNewIntent(tester, {
      'media_type': 'episode',
      'tmdb_id': 5,
      'show_tmdb_id': 1399,
      'season_number': null,
      'episode_number': 1,
    });
    expect(find.byType(EpisodeScreen), findsNothing);
  });

  testWidgets('signed out, a notification tap lands on login without a crash', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    _mockChannels();
    _installInitial({
      'media_type': 'movie',
      'tmdb_id': 603,
      'show_tmdb_id': null,
      'season_number': null,
      'episode_number': null,
    });
    final state = _signedOut();
    await _mount(tester, state);
    expect(find.byType(MovieScreen), findsNothing);
    expect(find.byType(Scaffold), findsWidgets);
    await _sendNewIntent(tester, {
      'media_type': 'movie',
      'tmdb_id': 604,
      'show_tmdb_id': null,
      'season_number': null,
      'episode_number': null,
    });
    expect(find.byType(MovieScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('parseReleaseNotification', () {
    test('accepts numeric movie and episode ids', () {
      final movie = parseReleaseNotification({
        'media_type': 'movie',
        'tmdb_id': 603,
      });
      expect(movie?.isMovie, isTrue);
      expect(movie?.tmdbId, 603);
      final episode = parseReleaseNotification({
        'media_type': 'episode',
        'tmdb_id': '99',
        'show_tmdb_id': '1399',
        'season_number': 0,
        'episode_number': '3',
      });
      expect(episode?.isMovie, isFalse);
      expect(episode?.showTmdbId, 1399);
      expect(episode?.seasonNumber, 0);
      expect(episode?.episodeNumber, 3);
    });

    test('rejects URLs, routes, negative ids and incomplete episodes', () {
      expect(
        parseReleaseNotification('https://scrob.example/movie/603'),
        isNull,
      );
      expect(parseReleaseNotification('movie/603'), isNull);
      expect(parseReleaseNotification(null), isNull);
      expect(
        parseReleaseNotification({
          'media_type': 'movie',
          'tmdb_id': 'https://scrob.example/movie/603',
        }),
        isNull,
      );
      expect(
        parseReleaseNotification({'media_type': 'movie', 'tmdb_id': -1}),
        isNull,
      );
      expect(
        parseReleaseNotification({'media_type': 'movie', 'tmdb_id': 0}),
        isNull,
      );
      expect(
        parseReleaseNotification({'media_type': 'show', 'tmdb_id': 603}),
        isNull,
      );
      expect(
        parseReleaseNotification({
          'media_type': 'movie',
          'tmdb_id': 603,
          'route': '/movie/603',
        })?.tmdbId,
        603,
      );
      expect(
        parseReleaseNotification({
          'media_type': 'episode',
          'tmdb_id': 99,
          'show_tmdb_id': 1399,
          'season_number': 1,
        }),
        isNull,
      );
      expect(
        parseReleaseNotification({
          'media_type': 'episode',
          'tmdb_id': 99,
          'show_tmdb_id': '1399abc',
          'season_number': 1,
          'episode_number': 1,
        }),
        isNull,
      );
    });

    test('parses the map the Android activity sends', () {
      final target = parseReleaseNotification(<String, Object?>{
        'media_type': 'episode',
        'tmdb_id': 99,
        'show_tmdb_id': 1399,
        'season_number': 2,
        'episode_number': 3,
      });
      expect(target, isNotNull);
      expect(target!.isEpisode, isTrue);
      expect(target.showTmdbId, 1399);
      expect(target.seasonNumber, 2);
      expect(target.episodeNumber, 3);
    });
  });
}
