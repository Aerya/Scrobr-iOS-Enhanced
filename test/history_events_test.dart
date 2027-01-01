import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/history_events.dart';

class _EventsState extends AppState {
  final posts = <(String, Object?)>[];
  final deletes = <String>[];
  Object? deleteError;
  Object? postError;
  Set<int> failingIds = {};
  Map<String, Object?> postErrorsByPath = {};

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final error = postErrorsByPath[path] ?? postError;
    if (error != null) throw error;
    final ids = (body as Map)['ids'] as List;
    if (ids.any(failingIds.contains)) throw ApiException(500, 'boom');
    posts.add((path, body));
    return {'status': 'ok'};
  }

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    if (deleteError != null) throw deleteError!;
    deletes.add(path);
    return {'status': 'ok'};
  }
}

void main() {
  test('chunks ids to the server limit and keeps their order', () {
    final ids = [for (var i = 1; i <= 1001; i++) i];
    final chunks = chunkHistoryEventIds(ids);
    expect(chunks.map((c) => c.length).toList(), [1000, 1]);
    expect(chunks.first.first, 1);
    expect(chunks.first.last, 1000);
    expect(chunks.last, [1001]);
    expect(chunkHistoryEventIds(const []), isEmpty);
    expect(chunkHistoryEventIds(ids, limit: 500).map((c) => c.length), [
      500,
      500,
      1,
    ]);
  });

  test('only 404 and 405 mean the bulk endpoint is missing', () {
    expect(
      isMissingHistoryBulkEndpoint(ApiException(404, 'not found')),
      isTrue,
    );
    expect(isMissingHistoryBulkEndpoint(ApiException(405, 'method')), isTrue);
    for (final status in const [400, 401, 403, 422, 500, 502]) {
      expect(
        isMissingHistoryBulkEndpoint(ApiException(status, 'x')),
        isFalse,
        reason: '$status',
      );
    }
    expect(isMissingHistoryBulkEndpoint(Exception('offline')), isFalse);
  });

  test(
    'bulk delete sends one POST per chunk and counts all as deleted',
    () async {
      final state = _EventsState();
      addTearDown(state.dispose);
      final result = await deleteHistoryEvents(state, [
        for (var i = 1; i <= 1200; i++) i,
      ]);
      expect(result.total, 1200);
      expect(result.deleted, 1200);
      expect(result.failed, isEmpty);
      expect(result.usedBulk, isTrue);
      expect(state.deletes, isEmpty);
      expect(state.posts.map((p) => p.$1).toSet(), {'/history/events/delete'});
      final bodies = state.posts.map((p) => p.$2 as Map).toList();
      expect(bodies.map((b) => (b['ids'] as List).length), [1000, 200]);
    },
  );

  test(
    'an older server falls back to the per-item delete for every id',
    () async {
      final state = _EventsState()
        ..postErrorsByPath = {
          '/history/events/delete': ApiException(404, 'no'),
        };
      addTearDown(state.dispose);
      final result = await deleteHistoryEvents(state, [4, 5, 6]);
      expect(result.usedBulk, isFalse);
      expect(result.deleted, 3);
      expect(result.failed, isEmpty);
      expect(state.deletes, [
        '/history/event/4',
        '/history/event/5',
        '/history/event/6',
      ]);
      // Only the first chunk tried the bulk endpoint; the fallback sticks.
      expect(state.posts, isEmpty);
    },
  );

  test('a 405 from a proxy also falls back to per-item deletes', () async {
    final state = _EventsState()
      ..postErrorsByPath = {'/history/events/delete': ApiException(405, 'no')};
    addTearDown(state.dispose);
    final result = await deleteHistoryEvents(state, [7]);
    expect(result.usedBulk, isFalse);
    expect(state.deletes, ['/history/event/7']);
  });

  test(
    'a failed chunk keeps its ids as failed and the rest still go',
    () async {
      final state = _EventsState()..failingIds = {2};
      addTearDown(state.dispose);
      final result = await deleteHistoryEvents(state, [1, 2], limit: 1);
      expect(result.total, 2);
      expect(result.failed, {2});
      expect(result.deleted, 1);
      expect(result.usedBulk, isTrue);
      expect(state.posts, hasLength(1));
      expect((state.posts.single.$2 as Map)['ids'], [1]);
    },
  );

  test('a failed per-item delete is counted as failed', () async {
    final state = _EventsState()
      ..postErrorsByPath = {'/history/events/delete': ApiException(404, 'no')}
      ..deleteError = ApiException(500, 'down');
    addTearDown(state.dispose);
    final result = await deleteHistoryEvents(state, [1, 2]);
    expect(result.failed, {1, 2});
    expect(result.deleted, 0);
  });

  test('redate moves ids in chunks with a UTC timestamp', () async {
    final state = _EventsState();
    addTearDown(state.dispose);
    final when = DateTime.utc(2026, 2, 3, 4, 5, 6);
    final result = await redateHistoryEvents(state, [
      for (var i = 1; i <= 1001; i++) i,
    ], when);
    expect(result.updated, 1001);
    expect(result.failed, isEmpty);
    expect(result.unsupported, isFalse);
    final bodies = state.posts.map((p) => p.$2 as Map).toList();
    expect(bodies.map((b) => (b['ids'] as List).length), [1000, 1]);
    expect(bodies.first['watched_at'], '2026-02-03T04:05:06.000Z');
    expect(state.posts.map((p) => p.$1).toSet(), {'/history/events/redate'});
  });

  test(
    'redate on an older server changes nothing and says unsupported',
    () async {
      final state = _EventsState()
        ..postErrorsByPath = {
          '/history/events/redate': ApiException(404, 'no'),
        };
      addTearDown(state.dispose);
      final result = await redateHistoryEvents(state, [
        1,
        2,
      ], DateTime.utc(2026));
      expect(result.unsupported, isTrue);
      expect(result.failed, {1, 2});
      expect(result.updated, 0);
    },
  );

  test(
    'a failed redate chunk keeps its ids and the next chunk still runs',
    () async {
      final state = _EventsState()..failingIds = {1};
      addTearDown(state.dispose);
      final result = await redateHistoryEvents(
        state,
        [1, 2],
        DateTime.utc(2026),
        limit: 1,
      );
      expect(result.unsupported, isFalse);
      expect(result.failed, {1});
      expect(result.updated, 1);
    },
  );
}
