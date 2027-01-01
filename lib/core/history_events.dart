import 'api.dart';
import 'app_state.dart';

/// Largest number of event ids one bulk history request may carry. Scrob's
/// /history/events/delete and /history/events/redate reject more than 1000.
const historyEventsBulkLimit = 1000;

/// Splits event ids into chunks no larger than [limit], keeping their order.
List<List<int>> chunkHistoryEventIds(
  Iterable<int> ids, {
  int limit = historyEventsBulkLimit,
}) {
  final all = ids.toList();
  return [
    for (var start = 0; start < all.length; start += limit)
      all.sublist(
        start,
        start + limit > all.length ? all.length : start + limit,
      ),
  ];
}

/// Whether the server answered "no such endpoint" for a bulk history call.
/// Older Scrobs do not have /history/events/delete or /history/events/redate
/// and answer 404 or 405, which means the caller should use the older path.
bool isMissingHistoryBulkEndpoint(Object error) =>
    error is ApiException && (error.status == 404 || error.status == 405);

/// What a bulk history delete did: the ids that were removed and the ids
/// that are still there (failed). Both are counts the user is told about.
class HistoryEventsDeleteResult {
  const HistoryEventsDeleteResult({
    required this.total,
    required this.failed,
    required this.usedBulk,
  });

  final int total;
  final Set<int> failed;

  /// False when the server does not offer the bulk endpoint and every id
  /// went through the per-item delete instead.
  final bool usedBulk;

  int get deleted => total - failed.length;
}

/// Deletes the selected history events. Sends POST /history/events/delete in
/// chunks of at most [limit]; a 404/405 from an older server falls back to the
/// per-item DELETE /history/event/{id} path (once, then all later chunks use
/// it directly). Any other failure leaves that chunk's ids in [failed] and
/// keeps going with the next chunk, so the rest are still deleted.
Future<HistoryEventsDeleteResult> deleteHistoryEvents(
  AppState app,
  Iterable<int> ids, {
  int limit = historyEventsBulkLimit,
}) async {
  final all = ids.toList();
  final failed = <int>{};
  var useBulk = true;
  for (final chunk in chunkHistoryEventIds(all, limit: limit)) {
    if (!useBulk) {
      failed.addAll(await _deleteEventsIndividually(app, chunk));
      continue;
    }
    try {
      await app.post('/history/events/delete', {'ids': chunk});
    } catch (error) {
      if (isMissingHistoryBulkEndpoint(error)) {
        // Older servers have no bulk endpoint: use the per-item path for
        // this chunk and every later one.
        useBulk = false;
        failed.addAll(await _deleteEventsIndividually(app, chunk));
      } else {
        failed.addAll(chunk);
      }
    }
  }
  return HistoryEventsDeleteResult(
    total: all.length,
    failed: failed,
    usedBulk: useBulk,
  );
}

Future<Set<int>> _deleteEventsIndividually(AppState app, List<int> ids) async {
  final failed = <int>{};
  for (final id in ids) {
    try {
      await app.delete('/history/event/$id');
    } catch (_) {
      failed.add(id);
    }
  }
  return failed;
}
