import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/home_screen.dart';
import 'package:scrobr/widgets/movie_poster_tile.dart';
import 'package:scrobr/widgets/up_next_tile.dart';

/// Home state whose endpoints can be switched to fail, per request.
class _HomeState extends AppState {
  bool failNextUp = false;
  bool failProgress = false;
  bool failWatchlist = false;
  bool failFollowing = false;
  List<Map<String, dynamic>> nextUp = [];
  List<Map<String, dynamic>> progress = [];
  List<Map<String, dynamic>> watchlist = [];
  List<Map<String, dynamic>> following = [];
  final calls = <String>[];

  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    calls.add(path);
    if (path == '/history/next-up') {
      if (failNextUp) return null;
      return {'next_up': nextUp};
    }
    if (path == '/history/progress') {
      if (failProgress) return null;
      return {'shows': progress};
    }
    if (path == '/lists') {
      if (failWatchlist) return null;
      return {
        'lists': [
          {'id': 7, 'is_watchlist': true},
        ],
      };
    }
    if (path == '/lists/7') {
      if (failWatchlist) return null;
      return {'items': watchlist};
    }
    return null;
  }

  @override
  Future<List<Map<String, dynamic>>> followingItems({
    bool refresh = false,
  }) async {
    if (failFollowing) throw ApiException(0, 'Request timed out');
    return following;
  }
}

Map<String, dynamic> _showRow(int id, String title) => {
  'show_tmdb_id': id,
  'show_title': title,
  'title': 'Episode 1',
  'type': 'episode',
  'tmdb_id': 900 + id,
  'season_number': 1,
  'episode_number': 1,
  'air_date': '2020-01-01',
};

Map<String, dynamic> _movieRow(int id, String title) => {
  'media': {
    'tmdb_id': id,
    'title': title,
    'type': 'movie',
    'release_date': '2020-01-01',
  },
};

/// Lets every pending future finish and the frame after it render. The
/// skeleton shimmers forever, so pumpAndSettle cannot be used here.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_HomeState> _pumpHome(WidgetTester tester, _HomeState state) async {
  state.server = 'https://scrob.example';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const HomeScreen()),
    ),
  );
  await _frames(tester);
  return state;
}

Future<void> _pull(WidgetTester tester, int which) async {
  // The pager keeps only the current page's RefreshIndicator built.
  final finder = find.byType(RefreshIndicator);
  final target = finder.evaluate().length > which
      ? finder.at(which)
      : finder.first;
  await tester.fling(target, const Offset(0, 300), 800);
  await _frames(tester);
}

Future<void> _openMovies(WidgetTester tester) async {
  await tester.tap(find.text('Movies'));
  await _frames(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a failed Up Next refresh keeps the shows already loaded', (
    tester,
  ) async {
    final state = await _pumpHome(
      tester,
      _HomeState()..nextUp = [_showRow(1, 'Orbit')],
    );
    expect(find.text('Orbit'), findsOneWidget);

    // The refresh fails on both parts: the show must stay on screen and in
    // storage, with a quiet note instead of the "caught up" empty state.
    state.failNextUp = true;
    state.failProgress = true;
    await _pull(tester, 0);
    expect(find.text('Orbit'), findsOneWidget);
    expect(find.text('You are all caught up'), findsNothing);
    expect(
      find.text("Couldn't refresh. Showing saved titles."),
      findsOneWidget,
    );
    final prefs = await SharedPreferences.getInstance();
    final key =
        'scrobr_up_next_shows_${state.userId ?? 0}_${state.server.hashCode}';
    expect(prefs.getString(key), contains('Orbit'));
  });

  testWidgets('a half-failed Up Next refresh shows the part that worked', (
    tester,
  ) async {
    final state = await _pumpHome(
      tester,
      _HomeState()
        ..nextUp = [_showRow(1, 'Orbit')]
        ..progress = [
          {'tmdb_id': 1, 'episodes_watched': 3, 'episodes_total': 10},
        ],
    );
    expect(find.text('Orbit'), findsOneWidget);

    // Up Next fails, progress answers with new counts: the existing shows
    // stay (nothing is blanked) and the new progress is applied.
    state.failNextUp = true;
    state.progress = [
      {'tmdb_id': 1, 'episodes_watched': 4, 'episodes_total': 10},
    ];
    await _pull(tester, 0);
    expect(find.text('Orbit'), findsOneWidget);
    expect(find.text('You are all caught up'), findsNothing);
    expect(
      find.text("Couldn't refresh. Showing saved titles."),
      findsOneWidget,
    );
    final tile = tester.widget<UpNextTile>(find.byType(UpNextTile));
    expect(tile.watched, 4);
  });

  testWidgets('a first run where Next Up fails says so instead of caught up', (
    tester,
  ) async {
    // No cache and no rows: progress answers, Next Up fails. The screen
    // must show the error, not "You are all caught up".
    final state = _HomeState()
      ..failNextUp = true
      ..progress = [
        {'tmdb_id': 1, 'episodes_watched': 3, 'episodes_total': 10},
      ];
    await _pumpHome(tester, state);
    expect(find.text('You are all caught up'), findsNothing);
    expect(find.text('Could not load your Up Next'), findsOneWidget);
  });

  testWidgets('a failed movies refresh keeps the movies already shown', (
    tester,
  ) async {
    final state = await _pumpHome(
      tester,
      _HomeState()..watchlist = [_movieRow(10, 'Arrival')],
    );
    await _openMovies(tester);
    final key =
        'scrobr_up_next_movies_${state.userId ?? 0}_${state.server.hashCode}';
    final prefs0 = await SharedPreferences.getInstance();
    expect(prefs0.getString(key), contains('Arrival'));
    await _pull(tester, 1);
    expect(find.byType(MoviePosterTile), findsOneWidget);

    // Both sources fail: the poster stays, and the cache is not overwritten
    // with an empty list.
    state.failWatchlist = true;
    state.failFollowing = true;
    await _pull(tester, 1);
    expect(find.byType(MoviePosterTile), findsOneWidget);
    expect(find.text('No movies saved'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(key), contains('Arrival'));
  });

  testWidgets('only the failed movie source keeps its cached rows', (
    tester,
  ) async {
    final state = await _pumpHome(
      tester,
      _HomeState()
        ..watchlist = [_movieRow(10, 'Arrival')]
        ..following = [
          {
            'media': {
              'tmdb_id': 20,
              'title': 'Solaris',
              'type': 'movie',
              'release_date': '2020-01-01',
            },
          },
        ],
    );
    await _openMovies(tester);
    expect(find.byType(MoviePosterTile), findsNWidgets(2));

    // Following now fails while the watchlist answers with a new movie: the
    // follow-only movie stays and the new watchlist movie appears.
    state.failFollowing = true;
    state.watchlist = [_movieRow(11, 'Moon')];
    await _pull(tester, 1);
    expect(find.byType(MoviePosterTile), findsNWidgets(2));
    final titles = find
        .byType(MoviePosterTile)
        .evaluate()
        .map((e) => (e.widget as MoviePosterTile).title)
        .toList();
    expect(titles, containsAll(['Solaris', 'Moon']));
    expect(titles, isNot(contains('Arrival')));
  });

  testWidgets(
    'opening Home offline keeps cached movies on screen and in storage',
    (tester) async {
      // Previous session left a cached Movies list on disk. This launch is
      // offline: every request fails from the start.
      final state = _HomeState()
        ..failNextUp = true
        ..failProgress = true
        ..failWatchlist = true
        ..failFollowing = true;
      state.server = 'https://scrob.example';
      final moviesKey =
          'scrobr_up_next_movies_${state.userId ?? 0}_${state.server.hashCode}';
      final showsKey =
          'scrobr_up_next_shows_${state.userId ?? 0}_${state.server.hashCode}';
      final seedMovies = jsonEncode({
        'movies': [_movieRow(10, 'Arrival')],
        'showAddedAt': <String, String>{},
      });
      final seedShows = jsonEncode({
        'shows': [_showRow(1, 'Orbit')],
        'progress': <dynamic>[],
      });
      SharedPreferences.setMockInitialValues({
        'scrobr_home_tab': 'movies',
        moviesKey: seedMovies,
        showsKey: seedShows,
      });

      await _pumpHome(tester, state);

      // The cached poster is on screen, and storage still holds the seeded
      // cache (not an empty list written by the failed refresh).
      expect(find.byType(MoviePosterTile), findsOneWidget);
      expect(find.text('No movies saved'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(moviesKey), seedMovies);
      expect(prefs.getString(showsKey), seedShows);
      // The note explains why a refresh did not bring anything new.
      expect(
        find.text("Couldn't refresh. Showing saved titles."),
        findsWidgets,
      );
    },
  );

  testWidgets(
    'a cold start from an old cache keeps the watchlist movies when it fails',
    (tester) async {
      // Older caches did not store which source each movie came from. The
      // watchlist fails and Following works: the cached watchlist movie must
      // stay (it is not in the fresh Following answer) and the cache must not
      // lose it.
      final state = _HomeState()
        ..failWatchlist = true
        ..following = [
          {
            'media': {
              'tmdb_id': 20,
              'title': 'Solaris',
              'type': 'movie',
              'release_date': '2020-01-01',
            },
          },
        ];
      state.server = 'https://scrob.example';
      final moviesKey =
          'scrobr_up_next_movies_${state.userId ?? 0}_${state.server.hashCode}';
      SharedPreferences.setMockInitialValues({
        'scrobr_home_tab': 'movies',
        moviesKey: jsonEncode({
          'movies': [_movieRow(10, 'Arrival')],
          'showAddedAt': <String, String>{},
        }),
      });

      await _pumpHome(tester, state);

      final titles = find
          .byType(MoviePosterTile)
          .evaluate()
          .map((e) => (e.widget as MoviePosterTile).title)
          .toList();
      expect(titles, containsAll(['Arrival', 'Solaris']));
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(moviesKey)!;
      expect(saved, contains('Arrival'));
      expect(saved, contains('Solaris'));
    },
  );

  testWidgets('a full movie refresh drops the show dates of removed titles', (
    tester,
  ) async {
    // A show that was in the watchlist before (and so has a stored added
    // date) is gone after a full successful refresh: its date must not
    // linger in the cache.
    final state = await _pumpHome(
      tester,
      _HomeState()..watchlist = [_movieRow(10, 'Arrival')],
    );
    final key =
        'scrobr_up_next_movies_${state.userId ?? 0}_${state.server.hashCode}';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode({
        'movies': [_movieRow(10, 'Arrival')],
        'showAddedAt': {'999': '2020-01-01T00:00:00Z'},
      }),
    );
    await _openMovies(tester);
    await _pull(tester, 1);
    final saved = jsonDecode(
      (await SharedPreferences.getInstance()).getString(key)!,
    ) as Map<String, dynamic>;
    final dates = saved['showAddedAt'] as Map<String, dynamic>;
    expect(dates.containsKey('999'), isFalse);
  });
}
