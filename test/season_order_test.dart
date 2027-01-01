import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/actions.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/season_collect.dart';

class _SeasonState extends AppState {
  final posts = <(String, Object?)>[];
  final deletes = <(String, Map<String, dynamic>?)>[];

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    posts.add((path, body));
    return {};
  }

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    deletes.add((path, query));
    return {};
  }
}

Future<void> _pump(
  WidgetTester tester,
  _SeasonState state,
  Future<bool> Function(BuildContext) action,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: state,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => action(context),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('marking a season sends the order currently shown', (
    tester,
  ) async {
    final state = _SeasonState();
    addTearDown(state.dispose);
    await _pump(
      tester,
      state,
      (context) =>
          markSeasonWatched(context, 42, 3, episodeOrder: 'tvdb:official'),
    );
    expect(state.posts.single.$1, '/history/season');
    expect(state.posts.single.$2, {
      'series_tmdb_id': 42,
      'season_number': 3,
      'episode_order': 'tvdb:official',
    });
  });

  testWidgets('unmarking a season sends the order currently shown', (
    tester,
  ) async {
    final state = _SeasonState();
    addTearDown(state.dispose);
    await _pump(
      tester,
      state,
      (context) =>
          unmarkSeasonWatched(context, 42, 3, episodeOrder: 'tmdb:aired'),
    );
    expect(state.deletes.single.$1, '/history/season');
    expect(state.deletes.single.$2, {
      'series_tmdb_id': 42,
      'season_number': 3,
      'episode_order': 'tmdb:aired',
    });
  });

  testWidgets('an unknown order is left out of the request', (tester) async {
    final state = _SeasonState();
    addTearDown(state.dispose);
    await _pump(tester, state, (context) => markSeasonWatched(context, 42, 3));
    expect(state.posts.single.$2, {'series_tmdb_id': 42, 'season_number': 3});
  });

  test('season helpers carry episode_order only when one is given', () {
    expect(
      seasonCollectBody(
        seriesTmdbId: 42,
        seasonNumber: 3,
        episodeOrder: 'tvdb:official',
      )['episode_order'],
      'tvdb:official',
    );
    expect(
      seasonUncollectQuery(
        seriesTmdbId: 42,
        seasonNumber: 3,
        episodeOrder: 'tvdb:official',
      )['episode_order'],
      'tvdb:official',
    );
    expect(
      seasonCollectBody(
        seriesTmdbId: 42,
        seasonNumber: 3,
      ).containsKey('episode_order'),
      isFalse,
    );
  });
}
