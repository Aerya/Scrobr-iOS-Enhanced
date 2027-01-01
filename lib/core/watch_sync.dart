import '../l10n/strings.dart';
import 'api.dart';
import 'format.dart';

class QueuedWatch {
  const QueuedWatch({
    required this.key,
    required this.label,
    required this.body,
    this.notFoundAttempts = 0,
  });

  final String key;
  final String label;
  final Map<String, dynamic> body;

  /// How many times the server answered 404 for this item. A 404 can be a
  /// temporary TMDB/lookup failure wrapped as "not found", so an item is only
  /// dropped after repeated 404s ([maxWatchNotFoundAttempts]). Stored items
  /// from older versions have no such field and start at 0.
  final int notFoundAttempts;

  QueuedWatch withNotFoundAttempts(int attempts) => QueuedWatch(
    key: key,
    label: label,
    body: body,
    notFoundAttempts: attempts,
  );

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'body': body,
    if (notFoundAttempts > 0) 'not_found_attempts': notFoundAttempts,
  };

  static QueuedWatch? fromJson(Object? value) {
    if (value is! Map) return null;
    final key = value['key'];
    final label = value['label'];
    final body = value['body'];
    if (key is! String || key.isEmpty || body is! Map) return null;
    final attempts = value['not_found_attempts'];
    return QueuedWatch(
      key: key,
      label: label is String ? label : tr("Watched item"),
      body: Map<String, dynamic>.from(body),
      notFoundAttempts: attempts is int && attempts > 0 ? attempts : 0,
    );
  }
}

/// Number of 404 answers after which a queued watch is dropped as rejected.
const maxWatchNotFoundAttempts = 5;

/// The stored queue items to merge into the live queue: keeping the stored
/// order, every item whose key is not in [skipKeys] (already queued, being
/// sent, or finished by the running flush and only waiting for its removal
/// from the stored batch to be written).
List<QueuedWatch> mergeStoredWatchQueue(
  List<QueuedWatch> stored, {
  required Set<String> skipKeys,
}) => [
  for (final action in stored)
    if (!skipKeys.contains(action.key)) action,
];

/// Turns a Home episode/movie into the payload the history endpoint expects.
Map<String, dynamic>? watchBodyFor(Map<String, dynamic> media) {
  final type = normalizedMediaType(media);
  if (type == null) return null;
  if (type == 'episode') {
    final show = media.i('show_tmdb_id') ?? media.i('series_tmdb_id');
    final tmdb = media.i('tmdb_id');
    if (show == null || tmdb == null) return null;
    return {
      'media_type': 'episode',
      'tmdb_id': tmdb,
      'series_tmdb_id': show,
      'season_number': media.i('season_number'),
      'episode_number': media.i('episode_number'),
      'completed': true,
    };
  }
  final tmdb = media.i('tmdb_id');
  if (tmdb == null) return null;
  return {'media_type': type, 'tmdb_id': tmdb, 'completed': true};
}

/// The `watched_at` the history endpoint expects: an ISO-8601 instant in UTC.
/// The server records the date as sent (converted to UTC on the server), so
/// sending the tap time in UTC keeps the play at the moment it was marked.
String watchTimestamp(DateTime time) => time.toUtc().toIso8601String();

String? watchKeyFor(Map<String, dynamic> media) {
  final type = normalizedMediaType(media);
  if (type == null) return null;
  if (type == 'episode') {
    final show = media.i('show_tmdb_id') ?? media.i('series_tmdb_id');
    final season = media.i('season_number');
    final episode = media.i('episode_number');
    if (show == null || season == null || episode == null) return null;
    return 'episode:$show:$season:$episode';
  }
  final tmdb = media.i('tmdb_id');
  return tmdb == null ? null : '$type:$tmdb';
}

String watchLabelFor(Map<String, dynamic> media) {
  final type = normalizedMediaType(media);
  if (type == 'episode') {
    final title = media.s('show_title') ?? media.s('title') ?? tr("Episode");
    final season = media.i('season_number');
    final episode = media.i('episode_number');
    if (season == null || episode == null) return title;
    return '$title · S${season.toString().padLeft(2, '0')}'
        'E${episode.toString().padLeft(2, '0')}';
  }
  return media.s('title') ?? tr("Untitled");
}

/// Whether the server decisively refuses this watch however often it is
/// retried: the request itself is invalid (400) or unprocessable (422), so the
/// item is dropped on its own instead of blocking the rest of the queue.
/// A 404 is not decisive: the server wraps lookup and network failures as
/// "not found" too, so it is retried a few times before the item is dropped.
/// Auth failures, rate limits, timeouts and server errors say nothing about
/// the item and keep it.
bool isPermanentWatchRejection(Object error) {
  if (error is! ApiException) return false;
  return error.status == 400 || error.status == 422;
}

/// Whether the server answered 404 for this watch (see
/// [maxWatchNotFoundAttempts]).
bool isWatchNotFound(Object error) =>
    error is ApiException && error.status == 404;

/// Whether the server refused this watch because the play is already recorded
/// at this time (409 duplicate_watch): the item is done, not rejected.
bool isDuplicateWatch(Object error) =>
    error is ApiException && error.status == 409;
