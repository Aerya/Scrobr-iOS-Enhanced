import 'app_state.dart';
import 'format.dart';

/// Older servers accept /history/season while ignoring through_episode, which
/// would mark the whole season. Only send explicit episode writes. Always read
/// fresh watch flags so a retry after a partial failure skips completed plays.
Future<({int completed, int total, Object? error})> watchThrough(
  AppState app, {
  required int show,
  required int season,
  required int through,
  required DateTime today,
}) async {
  if (show <= 0 || season <= 0 || through <= 0) {
    throw ArgumentError('Invalid episode range');
  }
  final account = app.currentAccountKey;
  final data = asMap(await app.get('/shows/$show/season/$season'));
  final episodes = data.maps('episodes')
    ..sort(
      (a, b) =>
          (a.i('episode_number') ?? 0).compareTo(b.i('episode_number') ?? 0),
    );
  final pending = <(int, int), Map<String, dynamic>>{};
  final day = DateTime.utc(today.year, today.month, today.day);
  for (final row in episodes) {
    final number = row.i('episode_number');
    final airDate = DateTime.tryParse(row.s('air_date') ?? '');
    if (number == null ||
        number <= 0 ||
        number > through ||
        (row.i('season_number') ?? season) != season ||
        row['watched'] != false ||
        airDate == null ||
        DateTime.utc(airDate.year, airDate.month, airDate.day).isAfter(day))
      continue;

    // The cutoff uses display order. Individual writes use canonical positions.
    final s = row.i('canonical_season_number') ?? season;
    final e = row.i('canonical_episode_number') ?? number;
    if (s < 0 || e <= 0) continue;
    pending[(s, e)] = {
      'media_type': 'episode',
      'completed': true,
      'series_tmdb_id': show,
      'season_number': s,
      'episode_number': e,
      if (row.i('tmdb_id') != null) 'tmdb_id': row.i('tmdb_id'),
    };
  }
  var completed = 0;
  Object? failure;
  try {
    for (final body in pending.values) {
      if (app.currentAccountKey != account) throw StateError('Account changed');
      await app.post('/history', body);
      completed++;
    }
  } catch (error) {
    failure = error;
  }
  if (completed > 0 && app.currentAccountKey == account) app.bumpHistory();
  return (completed: completed, total: pending.length, error: failure);
}
