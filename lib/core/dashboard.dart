import 'format.dart';

const dashboardSections = {
  'next_up': 'Next Up',
  'continue_watching': 'Continue Watching',
  'recently_added_movies': 'Recently Added Movies',
  'recently_added_episodes': 'Recently Added Episodes',
  'discover': 'Discover',
  'trending_movies': 'Trending Movies',
  'trending_shows': 'Trending Shows',
  'airing_today': 'Airing Today',
};

bool hasLayoutSetting(
  Map<String, dynamic>? settings,
  String key, {
  required bool apiKey,
}) => !apiKey && (settings?.containsKey(key) ?? false);

/// Match Scrob's saved order and append newly introduced sections.
Map<String, bool> dashboardLayout(Object? saved) {
  final result = <String, bool>{};
  if (saved is List) {
    for (final item in saved) {
      if (item is! Map) continue;
      final key = item['key'];
      if (key is String && dashboardSections.containsKey(key)) {
        result.putIfAbsent(key, () => item['visible'] != false);
      }
    }
  }
  for (final key in dashboardSections.keys) {
    result.putIfAbsent(key, () => true);
  }
  return result;
}

List<Map<String, Object>> dashboardPayload(Map<String, bool> layout) => [
  for (final entry in layout.entries)
    {'key': entry.key, 'visible': entry.value},
];

/// Collection and removal use different names for the local media identifier.
Map<String, dynamic>? episodeCollectionRequest(Map<String, dynamic> item) {
  final remove = item.b('in_library');
  final id = item.i('id');
  final tmdb = item.i('tmdb_id');
  final show = item.i('show_tmdb_id') ?? item.i('series_tmdb_id');
  final season = item.i('season_number');
  final episode = item.i('episode_number');
  if (id == null &&
      (tmdb == null ||
          (!remove && (show == null || season == null || episode == null))))
    return null;
  return {
    'media_type': 'episode',
    if (id != null) (remove ? 'id' : 'media_id'): id else 'tmdb_id': tmdb,
    if (!remove && id == null) ...{
      'series_tmdb_id': show,
      'season_number': season,
      'episode_number': episode,
    },
  };
}

bool listViewFor(Map<String, dynamic>? settings, String page) {
  final layout = asMap(settings?['view_modes'])[page];
  if (layout == 'grid' || layout == 'list') return layout == 'list';
  return page == 'next_up';
}

Map<String, dynamic> toggleViewPatch(
  Map<String, dynamic>? settings,
  String page,
) => {
  'view_modes': {
    ...asMap(settings?['view_modes']),
    page: listViewFor(settings, page) ? 'grid' : 'list',
  },
};
