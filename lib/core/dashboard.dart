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
