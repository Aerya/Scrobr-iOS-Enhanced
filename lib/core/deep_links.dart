import 'package:flutter/services.dart';

/// Native side sends the launching URL, any new VIEW intents, and taps on a
/// release notification (as a map of numeric ids) here.
class DeepLinks {
  static const _channel = MethodChannel('com.dw.scrobr/deeplinks');

  /// The launching destination: either a release-notification map (cold start
  /// from a notification tap) or the launching URL. The native side consumes
  /// the launch intent on the first call, so a later rotation or engine
  /// restart does not open the page again.
  static Future<Object?> initialTarget() async {
    try {
      return await _channel.invokeMethod<Object?>('getInitialLink');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Routes every native message: a release-notification map to
  /// [onNotification] while signed in, anything else to [onLink].
  /// [onNotificationHandled] is called when the app asks the native side to
  /// consume the intent after a notification target arrived.
  static void listen({
    required bool Function() isLoggedIn,
    required void Function(String url) onLink,
    required void Function(ReleaseNotification target) onNotification,
    Future<void> Function()? onNotificationHandled,
  }) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'link') {
        final url = call.arguments;
        if (url is String && url.isNotEmpty) onLink(url);
      } else if (call.method == 'notification') {
        final target = parseReleaseNotification(call.arguments);
        // Signed out, the tap only brings the app to its login screen.
        if (target != null) {
          // The intent is consumed the moment its target is read, whether or
          // not the session is signed in.
          try {
            await onNotificationHandled?.call();
          } on PlatformException {
            // Nothing more to do: the page still opens.
          } on MissingPluginException {
            // Not Android (tests).
          }
          if (isLoggedIn()) onNotification(target);
        }
      }
      return null;
    });
  }

  /// Tells the native side the launch intent's notification target has been
  /// handled (drop its extras), so reopening the app from Recents or a
  /// configuration change does not open the page a second time.
  static Future<void> consumeLaunch() async {
    try {
      await _channel.invokeMethod<void>('consumeLaunch');
    } on MissingPluginException {
      // Not Android (tests).
    } on PlatformException {
      // The next launch simply behaves like an ordinary one.
    }
  }
}

class DeepLinkTarget {
  const DeepLinkTarget({required this.tmdbId, required this.isShow});

  final int tmdbId;
  final bool isShow;
}

/// The destination of a tapped release notification. Built only from numeric
/// ids; the extras come from an exported activity and are untrusted.
class ReleaseNotification {
  const ReleaseNotification({
    required this.isMovie,
    required this.tmdbId,
    this.showTmdbId,
    this.seasonNumber,
    this.episodeNumber,
  });

  final bool isMovie;

  /// For an episode this is the episode's TMDB id, which the page does not use.
  final int tmdbId;
  final int? showTmdbId;
  final int? seasonNumber;
  final int? episodeNumber;

  bool get isEpisode => !isMovie;
}

/// Parses the map sent by the Android activity. Returns null for anything
/// missing, non-numeric or negative so the app just opens normally.
ReleaseNotification? parseReleaseNotification(Object? raw) {
  if (raw is! Map) return null;
  final type = raw['media_type'];
  final tmdbId = _positiveId(raw['tmdb_id']);
  if (tmdbId == null) return null;
  if (type == 'movie') {
    return ReleaseNotification(isMovie: true, tmdbId: tmdbId);
  }
  if (type != 'episode') return null;
  final show = _positiveId(raw['show_tmdb_id']);
  final season = _nonNegativeId(raw['season_number']);
  final episode = _nonNegativeId(raw['episode_number']);
  if (show == null || season == null || episode == null) return null;
  return ReleaseNotification(
    isMovie: false,
    tmdbId: tmdbId,
    showTmdbId: show,
    seasonNumber: season,
    episodeNumber: episode,
  );
}

int? _positiveId(Object? value) {
  final parsed = _nonNegativeId(value);
  return parsed != null && parsed > 0 ? parsed : null;
}

int? _nonNegativeId(Object? value) {
  int? parsed;
  if (value is int) {
    parsed = value;
  } else if (value is String) {
    parsed = int.tryParse(value.trim());
  }
  return parsed != null && parsed >= 0 ? parsed : null;
}

DeepLinkTarget? parseDeepLink(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !const ['http', 'https', 'scrobr'].contains(uri.scheme)) {
    return null;
  }
  final segments = [
    if (uri.scheme == 'scrobr' && uri.host.isNotEmpty) uri.host,
    ...uri.pathSegments,
  ].where((segment) => segment.isNotEmpty).toList(growable: false);
  if (segments.length < 2) return null;

  final kind = segments[0].toLowerCase();
  if (kind != 'movie' && kind != 'show' && kind != 'tv' && kind != 'series') {
    return null;
  }
  final numeric = RegExp(r'^\d+').firstMatch(segments[1])?.group(0);
  final id = int.tryParse(numeric ?? '');
  if (id == null || id <= 0) return null;
  return DeepLinkTarget(tmdbId: id, isShow: kind != 'movie');
}
