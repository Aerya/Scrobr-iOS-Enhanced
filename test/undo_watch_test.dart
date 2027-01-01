import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/actions.dart';
import 'package:scrobr/core/app_state.dart';

class _Account extends AppState {
  _Account({this.historyError, this.events});

  final Object? historyError;
  final List<Map<String, dynamic>>? events;
  final deletes = <(String, Map<String, dynamic>?)>[];
  final posts = <(String, Object?)>[];
  int historyBumps = 0;

  // Skip the real cache clear, which needs init()'s late _apiCache.
  @override
  void bumpHistory() => historyBumps++;

  @override
  void noteMovieWatched(int tmdbId, bool watched) {}

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    expect(path, '/history/item-events');
    expect(query, {'media_type': 'movie', 'tmdb_id': 7});
    if (historyError != null) throw historyError!;
    return {
      'watched': true,
      'events':
          events ??
          [
            {'id': 3, 'watched_at': '2026-01-02T20:30:00', 'source': 'manual'},
            {
              'id': 2,
              'watched_at': '2025-12-31T10:00:00.000Z',
              'source': 'plex',
            },
          ],
    };
  }

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    deletes.add((path, query));
    return {'status': 'ok'};
  }

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    posts.add((path, body));
    return {'status': 'ok'};
  }
}

Future<_Account> _unwatch(
  WidgetTester tester, {
  Object? historyError,
  List<Map<String, dynamic>>? events,
}) async {
  final account = _Account(historyError: historyError, events: events);
  addTearDown(account.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: account,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await toggleWatched(context, {
                  'type': 'movie',
                  'tmdb_id': 7,
                  'watched': true,
                }, promptRating: false);
              },
              child: const Text('Toggle'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Toggle'));
  // A short pump keeps the Undo snackbar on screen; pumpAndSettle would
  // wait out its display duration and dismiss it.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
  return account;
}

Map<String, dynamic> _movieBody(String? watchedAt) => {
  'media_type': 'movie',
  'tmdb_id': 7,
  'completed': true,
  'watched_at': watchedAt,
  // Undo records the plays again even within the duplicate window.
  'force': true,
};

void main() {
  testWidgets('undo restores every removed play at its own date', (
    tester,
  ) async {
    final account = await _unwatch(tester);
    expect(account.deletes.single.$1, '/history/item');
    expect(account.deletes.single.$2, {'tmdb_id': 7, 'media_type': 'movie'});
    expect(account.posts, isEmpty);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(account.posts.map((p) => p.$1).toList(), ['/history', '/history']);
    expect(account.posts.map((p) => p.$2).toList(), [
      _movieBody('2026-01-02T20:30:00'),
      _movieBody('2025-12-31T10:00:00.000Z'),
    ]);
  });

  testWidgets('a play with no known date is restored without inventing one', (
    tester,
  ) async {
    final account = await _unwatch(
      tester,
      events: [
        {'id': 1, 'watched_at': null, 'source': 'import'},
      ],
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(account.posts, hasLength(1));
    final body = account.posts.single.$2 as Map<String, dynamic>;
    expect(body.containsKey('watched_at'), isTrue);
    expect(body['watched_at'], isNull);
  });

  testWidgets('no Undo is offered when the history cannot be read', (
    tester,
  ) async {
    final account = await _unwatch(tester, historyError: Exception('offline'));
    expect(account.deletes, hasLength(1));
    expect(find.text('Undo'), findsNothing);
    expect(find.text('Marked as unwatched'), findsOneWidget);
  });

  testWidgets('an unwatch with no plays succeeds without an empty Undo', (
    tester,
  ) async {
    final account = await _unwatch(tester, events: const []);
    expect(account.deletes, hasLength(1));
    expect(account.posts, isEmpty);
    // Nothing to restore: no Undo that would do nothing.
    expect(find.text('Undo'), findsNothing);
    expect(find.text('Marked as unwatched'), findsOneWidget);
  });
}
