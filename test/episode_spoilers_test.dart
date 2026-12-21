import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/episode_spoilers.dart';

void main() {
  const raw = <String, dynamic>{
    'episode_number': 7,
    'show_title': 'Orbit',
    'title': 'Finale',
    'episode_name': 'Finale',
    'name': 'Finale',
    'runtime': 53,
    'overview': 'A surprise',
    'tmdb_rating': 9,
    'poster_path': 'poster',
    'still_path': 'still',
  };
  const settings = {
    'spoiler_protection': {
      'titles': true,
      'overviews': true,
      'runtime': true,
      'images': true,
      'ratings': true,
      'comments': true,
    },
  };

  test('older servers and unconfigured accounts show original fields', () {
    for (final config in <Map<String, dynamic>?>[
      null,
      {},
      {'spoiler_protection': null},
    ]) {
      final protection = EpisodeSpoilers(config, watched: false);
      expect(protection.active, isFalse);
      expect(protection.visible(raw), same(raw));
    }
  });

  test(
    'unwatched previews hide opted-in details without altering the source',
    () {
      final protection = EpisodeSpoilers(settings, watched: false);
      expect(protection.visible(raw), {
        'episode_number': 7,
        'show_title': 'Orbit',
      });
      expect(protection.hides('comments'), isTrue);
      expect(raw['title'], 'Finale');
    },
  );

  test('watched episodes include all fields and comments', () {
    final protection = EpisodeSpoilers(settings, watched: true);
    expect(protection.hides('comments'), isFalse);
    expect(protection.visible(raw), same(raw));
  });

  test('preferences work independently', () {
    final protection = EpisodeSpoilers({
      'spoiler_protection': {'titles': false, 'runtime': true},
    }, watched: false);
    expect(protection.visible(raw), {...raw}..remove('runtime'));
    expect(protection.hides('comments'), isFalse);
  });
}
