import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/watch_sync.dart';

void main() {
  test('builds the watched episode payload and stable key', () {
    final media = {
      'type': 'episode',
      'tmdb_id': 42,
      'show_tmdb_id': 7,
      'season_number': 2,
      'episode_number': 3,
      'show_title': 'Example',
    };
    expect(watchKeyFor(media), 'episode:7:2:3');
    expect(watchLabelFor(media), 'Example · S02E03');
    expect(watchBodyFor(media), {
      'media_type': 'episode',
      'tmdb_id': 42,
      'series_tmdb_id': 7,
      'season_number': 2,
      'episode_number': 3,
      'completed': true,
    });
  });

  test('builds movie payloads and ignores incomplete items', () {
    expect(watchBodyFor({'type': 'movie', 'tmdb_id': 9}), {
      'media_type': 'movie',
      'tmdb_id': 9,
      'completed': true,
    });
    expect(watchBodyFor({'type': 'episode', 'tmdb_id': 9}), isNull);
    expect(watchKeyFor({'type': 'movie'}), isNull);
  });

  test('watch timestamps are ISO-8601 instants in UTC', () {
    expect(
      watchTimestamp(DateTime.utc(2026, 3, 4, 5, 6, 7)),
      '2026-03-04T05:06:07.000Z',
    );
    final local = DateTime(2026, 3, 4, 10, 36, 7);
    expect(watchTimestamp(local), local.toUtc().toIso8601String());
    expect(watchTimestamp(local), endsWith('Z'));
  });

  test('only 400 and 422 are permanent rejections', () {
    for (final status in const [400, 422]) {
      expect(
        isPermanentWatchRejection(ApiException(status, 'rejected')),
        isTrue,
        reason: '$status',
      );
    }
    for (final status in const [
      0,
      401,
      403,
      404,
      408,
      409,
      429,
      500,
      502,
      503,
    ]) {
      expect(
        isPermanentWatchRejection(ApiException(status, 'retry later')),
        isFalse,
        reason: '$status',
      );
    }
    expect(isPermanentWatchRejection(Exception('socket closed')), isFalse);
    // A 404 can be a wrapped lookup/network failure; a 409 means recorded.
    expect(isWatchNotFound(ApiException(404, 'x')), isTrue);
    expect(isWatchNotFound(ApiException(400, 'x')), isFalse);
    expect(isDuplicateWatch(ApiException(409, 'x')), isTrue);
    expect(isDuplicateWatch(ApiException(404, 'x')), isFalse);
  });

  test('the stored queue merge skips keys already queued or finished', () {
    QueuedWatch item(String key) =>
        QueuedWatch(key: key, label: key, body: const {});
    final stored = [item('a'), item('b'), item('c'), item('d')];
    // 'a' is queued, 'b' is being sent, 'c' was just finished by the flush
    // and its removal from the stored batch is still pending.
    final merged = mergeStoredWatchQueue(stored, skipKeys: {'a', 'b', 'c'});
    expect(merged.map((item) => item.key).toList(), ['d']);
    expect(mergeStoredWatchQueue(stored, skipKeys: const {}), stored);
  });

  test('the 404 attempt count round-trips and old items start at zero', () {
    const old = {
      'key': 'movie:9',
      'label': 'Old',
      'body': {'media_type': 'movie', 'tmdb_id': 9, 'completed': true},
    };
    expect(QueuedWatch.fromJson(old)!.notFoundAttempts, 0);
    final counted = QueuedWatch.fromJson(old)!.withNotFoundAttempts(2);
    expect(counted.notFoundAttempts, 2);
    expect(QueuedWatch.fromJson(counted.toJson())!.notFoundAttempts, 2);
    expect(counted.toJson()['not_found_attempts'], 2);
  });
}
