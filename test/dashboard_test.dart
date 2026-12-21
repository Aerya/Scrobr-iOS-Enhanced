import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/dashboard.dart';

void main() {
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
