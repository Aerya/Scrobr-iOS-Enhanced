import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/screens/calendar_screen.dart';
import 'package:scrobr/core/calendar_notification_plan.dart';

void main() {
  test('only server-labelled watchlist rows get the calendar badge', () {
    final episode = <String, dynamic>{
      'show_tmdb_id': 21,
      'season_number': 1,
      'episode_number': 2,
    };
    expect(
      isWatchlistGroup([
        episode,
        {...episode, 'following': true},
      ]),
      isFalse,
    );
    final merged = mergeCalendarNotificationSources(
      server: [
        {...episode, 'from_watchlist': true},
      ],
      followed: [episode],
    );
    expect(merged, hasLength(1));
    expect(isWatchlistGroup(merged), isTrue);
  });
}
