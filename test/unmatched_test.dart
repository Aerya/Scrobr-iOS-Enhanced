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
}
