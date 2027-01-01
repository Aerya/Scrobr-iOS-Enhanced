import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/format.dart';

void main() {
  test('normalizes server origins', () {
    expect(AppState.normalizeOrigin(''), '');
    expect(
      AppState.normalizeOrigin('scrob.example.com'),
      'https://scrob.example.com',
    );
    expect(
      AppState.normalizeOrigin('https://scrob.example.com/api/proxy/'),
      'https://scrob.example.com',
    );
    expect(
      AppState.normalizeOrigin('HTTP://Example.com'),
      'http://example.com',
    );
    expect(
      AppState.normalizeOrigin('HTTPS://Scrob.Example.COM/Path/Case/'),
      'https://scrob.example.com/Path/Case',
    );
    expect(
      AppState.normalizeOrigin('https://Scrob.Example.com:8443'),
      'https://scrob.example.com:8443',
    );
    expect(
      AppState.normalizeOrigin('  http://[FD00::1]:8000  '),
      'http://[fd00::1]:8000',
    );
  });

  test('formats month-axis labels', () {
    expect(fmtMonthShort('2022-11'), 'Nov 22');
    expect(fmtMonthShort(''), '');
  });
}
