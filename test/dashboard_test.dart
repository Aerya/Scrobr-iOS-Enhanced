import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/dashboard.dart';

void main() {
  test(
    'view defaults preserve native layout and toggles retain other pages',
    () {
      expect(listViewFor(null, 'next_up'), true);
      expect(listViewFor({}, 'movies'), false);
      expect(listViewFor({'view_modes': null}, 'shows'), false);
      final current = {
        'view_modes': {'movies': 'list', 'next_up': 'grid'},
      };
      expect(listViewFor(current, 'next_up'), false);
      expect(toggleViewPatch(current, 'shows'), {
        'view_modes': {'next_up': 'grid', 'movies': 'list', 'shows': 'list'},
      });
      expect(toggleViewPatch(current, 'movies'), {
        'view_modes': {'next_up': 'grid', 'movies': 'grid'},
      });
      expect(current['view_modes']?['movies'], 'list');
    },
  );
  test('hero collection targets the episode rather than its series', () {
    const episode = {
      'show_tmdb_id': 44,
      'tmdb_id': 23,
      'season_number': 1,
      'episode_number': 4,
    };
    expect(episodeCollectionRequest(episode), {
      'media_type': 'episode',
      'series_tmdb_id': 44,
      'tmdb_id': 23,
      'season_number': 1,
      'episode_number': 4,
    });
    expect(episodeCollectionRequest({'id': 5}), {
      'media_type': 'episode',
      'media_id': 5,
    });
    expect(episodeCollectionRequest({'id': 5, 'in_library': true}), {
      'media_type': 'episode',
      'id': 5,
    });
    expect(episodeCollectionRequest({'tmdb_id': 23}), isNull);
  });
  test('legacy and API key sessions do not offer new settings', () {
    for (final settings in [null, <String, dynamic>{}]) {
      expect(
        hasLayoutSetting(settings, 'home_sections', apiKey: false),
        isFalse,
      );
    }
    const current = {'home_sections': null};
    expect(hasLayoutSetting(current, 'home_sections', apiKey: false), isTrue);
    expect(hasLayoutSetting(current, 'home_sections', apiKey: true), isFalse);
  });
  test(
    'dashboard respects order, hidden sections and newly added sections',
    () {
      final layout = dashboardLayout([
        {'key': 'airing_today', 'visible': false},
        {'key': 'airing_today', 'visible': true},
        {'key': 'unknown'},
        null,
      ]);
      expect(layout.keys.take(2), ['airing_today', 'next_up']);
      expect(layout.length, 8);
      expect(layout['airing_today'], false);
      expect(dashboardPayload(layout).first, {
        'key': 'airing_today',
        'visible': false,
      });
      expect(dashboardLayout(dashboardPayload(layout)), layout);
      expect(dashboardLayout(null).values.every((v) => v), true);
    },
  );
}
