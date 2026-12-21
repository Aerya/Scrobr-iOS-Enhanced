/// Scrob 2.41 echoes the scope it applied. Older servers silently ignore
/// unfamiliar query parameters, so never present unverified results.
class HistoryScope {
  const HistoryScope.show(int id, this.title, {this.season})
    : showId = id,
      listId = null;
  const HistoryScope.list(int id, this.title)
    : listId = id,
      showId = null,
      season = null;

  final String title;
  final int? showId;
  final int? listId;
  final int? season;

  Map<String, int> get query => {
    if (showId != null) 'show_tmdb_id': showId!,
    if (season != null) 'season': season!,
    if (listId != null) 'list_id': listId!,
  };

  bool matches(Map<String, dynamic> scope) => listId != null
      ? scope['kind'] == 'list' && scope['list_id'] == listId
      : scope['kind'] == 'show' &&
            scope['show_tmdb_id'] == showId &&
            scope['season'] == season;
}
