import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/screens/connections_screen.dart';

void main() {
  test(
    'only supported connections advertising the flag can change unmatched sync',
    () {
      for (final type in ['plex', 'jellyfin', 'emby']) {
        expect(canIgnoreUnmatched({'type': type}), isFalse);
        for (final flag in [false, true]) {
          expect(
            canIgnoreUnmatched({'type': type, 'ignore_unmatched': flag}),
            isTrue,
          );
        }
      }
      expect(
        canIgnoreUnmatched({'type': 'plex', 'ignore_unmatched': null}),
        isFalse,
      );
      expect(
        canIgnoreUnmatched({'type': 'stremio', 'ignore_unmatched': true}),
        isFalse,
      );
    },
  );

  test('saving a library selection sends the field the server reads', () {
    expect(librarySelectionBody({'type': 'plex'}, {'1', '4'}), {
      'library_keys': ['1', '4'],
    });
    for (final type in ['jellyfin', 'emby', 'silo']) {
      final body = librarySelectionBody({'type': type}, {'lib-a', 'lib-b'});
      expect(body, {
        'library_ids': ['lib-a', 'lib-b'],
      }, reason: type);
      expect(body.containsKey('library_keys'), isFalse, reason: type);
    }
    expect(librarySelectionBody({'type': 'jellyfin'}, {}), {
      'library_ids': <String>[],
    });
  });

  test('libraries are offered only for servers that return them', () {
    for (final type in ['plex', 'jellyfin', 'emby', 'silo']) {
      expect(hasLibraryPicker({'type': type}), isTrue, reason: type);
    }
    for (final type in ['nuvio', 'stremio', 'arvio']) {
      expect(hasLibraryPicker({'type': type}), isFalse, reason: type);
    }
  });
}
