import '../l10n/strings.dart';

/// The short status text for a Next Up item's `next_up_label`, or null when
/// there is nothing worth showing. The Scrob server only sends `new_season`
/// (episode 1 of season 2 or later) and `season_finale` (the last episode of
/// a season); unknown or missing values stay quiet rather than guessing.
String? nextUpLabelText(Object? raw) => switch (raw) {
  'new_season' => tr("New season"),
  'season_finale' => tr("Season finale"),
  _ => null,
};

/// The status text of a Next Up item, or null when it has none.
String? nextUpLabelOf(Map<String, dynamic> item) =>
    nextUpLabelText(item['next_up_label']);

/// [item] with its `next_up_label` dropped.
Map<String, dynamic> withoutNextUpLabel(Map<String, dynamic> item) {
  if (!item.containsKey('next_up_label')) return item;
  final copy = {...item};
  copy.remove('next_up_label');
  return copy;
}

/// Records which episode a `next_up_label` describes, so a row that moves on
/// to another episode after a check is not labelled with the previous one's
/// status.
Map<String, dynamic> tagNextUpLabel(Map<String, dynamic> item) {
  final season = item['season_number'];
  final episode = item['episode_number'];
  if (item['next_up_label'] == null || season == null || episode == null) {
    return item;
  }
  return {
    ...item,
    'status_season_number': season,
    'status_episode_number': episode,
  };
}

/// [item] with the status dropped once its episode numbers no longer match
/// the episode the status was computed for.
Map<String, dynamic> keepNextUpLabelFor(Map<String, dynamic> item) {
  if (item['next_up_label'] == null) return item;
  final sameEpisode =
      item['season_number'] == item['status_season_number'] &&
      item['episode_number'] == item['status_episode_number'];
  return sameEpisode ? item : withoutNextUpLabel(item);
}
