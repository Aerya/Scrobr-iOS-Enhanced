import 'format.dart';

/// Presentation only. Never redact the original values used for watch actions.
class EpisodeSpoilers {
  EpisodeSpoilers(Map<String, dynamic>? settings, {required bool watched})
    : _hidden = watched ? const {} : asMap(settings?['spoiler_protection']);

  final Map<String, dynamic> _hidden;

  bool hides(String key) => _hidden[key] == true;

  bool get active => _hidden.values.any((v) => v == true);

  Map<String, dynamic> visible(Map<String, dynamic> episode) {
    if (!active) return episode;
    final data = {...episode};
    if (hides('titles')) {
      data.remove('title');
      data.remove('name');
      data.remove('episode_name');
    }
    if (hides('images')) {
      data.remove('still_path');
      data.remove('poster_path');
    }
    if (hides('overviews')) data.remove('overview');
    if (hides('ratings')) data.remove('tmdb_rating');
    if (hides('runtime')) data.remove('runtime');
    return data;
  }
}
