import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/watch_through.dart';

Map<String, dynamic> _episode(int number) => {
  'season_number': 3,
  'episode_number': number,
  'tmdb_id': 70 + number,
  'air_date': '2026-12-21',
  'watched': false,
};

class _Server extends AppState {
  final rows = <Map<String, dynamic>>[];
  final writes = <Map<String, dynamic>>[];
  int? failOn;
  int reads = 0;

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    expect(path, '/shows/42/season/3');
    expect(cacheTtl, isNull);
    reads++;
    return {'episodes': rows};
  }

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    expect(path, '/history');
    final entry = body as Map<String, dynamic>;
    expect(entry['series_tmdb_id'], 42);
    if (failOn == entry['episode_number']) throw Exception('Offline');
    writes.add(entry);
    for (final row in rows) {
      if (row['tmdb_id'] == entry['tmdb_id']) row['watched'] = true;
    }
    return {};
  }

  @override
  void bumpHistory() => historyRevision++;
}

void main() {
  final day = DateTime(2026, 12, 21);
  test(
    'cutoff uses display order and writes only confirmed unwatched episodes',
    () async {
      final app = _Server();
      addTearDown(app.dispose);
      app.rows.addAll([
        _episode(6),
        {..._episode(1), 'watched': true},
        {..._episode(2), 'air_date': null},
        {..._episode(3), 'air_date': '2026-12-22'},
        {..._episode(4), 'season_number': 0},
        {
          ..._episode(5),
          'canonical_season_number': 1,
          'canonical_episode_number': 12,
        },
      ]);
      final result = await watchThrough(
        app,
        show: 42,
        season: 3,
        through: 5,
        today: day,
      );
      expect(result.error, isNull);
      expect(result.completed, 1);
      expect(app.writes.single, {
        'media_type': 'episode',
        'completed': true,
        'series_tmdb_id': 42,
        'season_number': 1,
        'episode_number': 12,
        'tmdb_id': 75,
      });
    },
  );

  test('stop on a failure and reread watched flags before resuming', () async {
    final app = _Server()..failOn = 2;
    addTearDown(app.dispose);
    app.rows.addAll([_episode(3), _episode(1), _episode(2), _episode(1)]);
    final failed = await watchThrough(
      app,
      show: 42,
      season: 3,
      through: 3,
      today: day,
    );
    expect(failed.error, isA<Exception>());
    expect(failed.total, 3);
    expect(failed.completed, 1);
    expect(app.historyRevision, 1);
    app.failOn = null;
    final retry = await watchThrough(
      app,
      show: 42,
      season: 3,
      through: 3,
      today: day,
    );
    expect(retry.completed, 2);
    expect(app.reads, 2);
    expect(app.writes.map((row) => row['episode_number']), [1, 2, 3]);
  });

  test('specials never trigger a read or write', () async {
    final app = _Server();
    addTearDown(app.dispose);
    await expectLater(
      watchThrough(app, show: 42, season: 0, through: 3, today: day),
      throwsArgumentError,
    );
    expect(app.reads, 0);
    expect(app.writes, isEmpty);
  });
}
