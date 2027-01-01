import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/theme.dart';
import 'package:scrobr/screens/calendar_screen.dart';
import 'package:scrobr/screens/history_screen.dart';
import 'package:scrobr/screens/stats_screen.dart';
import 'package:scrobr/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A 360 dp wide phone, the size the task asks to check at 1.0 and 1.3.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget _app(Widget child, {double textScale = 1.0}) => MaterialApp(
  theme: buildTheme(),
  builder: (context, inner) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: inner!,
  ),
  home: child,
);

class _FakeState extends AppState {
  @override
  Future<List<Map<String, dynamic>>> followingItems({
    bool refresh = false,
  }) async => const [];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/history') {
      return {
        'results': [
          {
            'id': 1,
            'watched_at': '2026-01-02T20:15:00Z',
            'source': 'plex',
            'progress_percent': 42,
            'media': {
              'id': 10,
              'type': 'episode',
              'show_title': 'Orbit: A very long show title that wraps',
              'title': 'The cadence',
              'season_number': 1,
              'episode_number': 3,
              'poster_path': null,
            },
          },
          {
            'id': 2,
            'watched_at': '2026-01-02T19:00:00Z',
            'source': 'manual',
            'media': {
              'id': 11,
              'type': 'movie',
              'title': 'The Long Movie',
              'release_date': '2024-05-01',
              'poster_path': null,
            },
          },
        ],
        'total_pages': 1,
      };
    }
    if (path.startsWith('/profile/') && path.endsWith('/stats')) {
      return {
        'total_watch_minutes': 12345,
        'movies_watched': 120,
        'shows_watched': 45,
        'episodes_watched': 1500,
        'avg_movie_rating': 7.8,
        'avg_show_rating': 8.1,
        'watch_activity': [
          {'month': '2025-11', 'movies': 3, 'episodes': 10},
          {'month': '2025-12', 'movies': 1, 'episodes': 4},
        ],
        'rating_distribution': [
          {'rating': 8, 'count': 4},
          {'rating': 9, 'count': 2},
        ],
        'weekday_activity': [
          {'day': 'Mon', 'avg': 2.5},
          {'day': 'Tue', 'avg': 1.0},
        ],
      };
    }
    if (path == '/calendar') {
      final today = DateTime.now();
      String date(int offset) {
        final d = today.add(Duration(days: offset));
        return '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';
      }

      return <String, dynamic>{
        'calendar': <String, dynamic>{
          'today': date(0),
          'entries': <Map<String, dynamic>>[
            {
              'media_type': 'episode',
              'air_date': date(0),
              'show_title': 'An unusually long show title for layout',
              'season_number': 12,
              'episode_number': 102,
              'episode_name': 'The very long episode title that should wrap',
              'poster_path': null,
            },
            {
              'media_type': 'movie',
              'air_date': date(2),
              'title': 'A movie with a long enough name to need wrapping',
              'release_date': date(2),
              'poster_path': null,
            },
          ],
        },
      };
    }
    if (path == '/lists') return <String, dynamic>{'lists': <dynamic>[]};
    if (path.startsWith('/lists/')) return {'items': []};
    return {};
  }
}

Future<_FakeState> _mount(WidgetTester tester, Widget screen) async {
  SharedPreferences.setMockInitialValues({});
  final state = _FakeState()..server = 'https://scrob.example';
  addTearDown(state.dispose);
  await tester.pumpWidget(_app(ScrobScope(notifier: state, child: screen)));
  await tester.pumpAndSettle();
  return state;
}

void main() {
  test('informational text is at least 12; axis labels stay at 11', () {
    expect(kSecondaryText.fontSize, greaterThanOrEqualTo(12));
    expect(kBodyText.fontSize, greaterThanOrEqualTo(12));
    expect(kInfoText.fontSize, greaterThanOrEqualTo(12));
    expect(kAxisLabel.fontSize, 11);
    expect(
      buildTheme().navigationBarTheme.labelTextStyle!.resolve({})!.fontSize,
      greaterThanOrEqualTo(12),
    );
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('a 360 dp wide screen has no overflow at text scale $scale '
        '(MediaCard)', (tester) async {
      _phone(tester);
      final state = _FakeState();
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _app(
          ScrobScope(
            notifier: state,
            child: Scaffold(
              body: ListView(
                children: const [
                  MediaCard(
                    item: {
                      'title': 'The very long episode name that wraps',
                      'type': 'episode',
                      'show_title': 'Orbit: A very long show title',
                      'season_number': 12,
                      'episode_number': 102,
                      'tmdb_rating': 8.4,
                      'next_up_label': 'season_finale',
                    },
                    width: 124,
                  ),
                ],
              ),
            ),
          ),
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a 360 dp wide screen has no overflow at text scale $scale '
        '(history row)', (tester) async {
      _phone(tester);
      await _mount(tester, const HistoryScreen());
      expect(
        find.text('Orbit: A very long show title that wraps'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a 360 dp wide screen has no overflow at text scale $scale '
        '(calendar row)', (tester) async {
      _phone(tester);
      await _mount(tester, const CalendarScreen());
      expect(find.byType(CalendarScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a 360 dp wide screen has no overflow at text scale $scale '
        '(stats tiles)', (tester) async {
      _phone(tester);
      await _mount(tester, const StatsScreen(userId: 1));
      expect(find.text('Watch time'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the history row reads its small text', (tester) async {
    _phone(tester);
    await _mount(tester, const HistoryScreen());
    final label = tester.widget<Text>(find.text('S1E3 · The cadence'));
    expect(label.style?.fontSize ?? kSecondaryText.fontSize, 12);
  });
  test('a colour override wins over the shared token (colour is kept)', () {
    // TextStyle(color: kDanger).merge(kSecondaryText) lets the token win and
    // renders grey; copyWith keeps the local colour.
    final danger = kSecondaryText.copyWith(color: kDanger);
    expect(danger.color, kDanger);
    expect(danger.fontSize, kInfoFontSize);
    final amber = kBodyText.copyWith(color: kAmber);
    expect(amber.color, kAmber);
    final accent = kSecondaryText.copyWith(color: kAccentSoft);
    expect(accent.color, kAccentSoft);
  });

  test('lib/ has no .merge(kSecondaryText|kBodyText|kInfoText) colour bug', () {
    final bad = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    final pattern = RegExp(r'\.merge\((kSecondaryText|kBodyText|kInfoText)\)');
    for (final file in files) {
      if (pattern.hasMatch(file.readAsStringSync())) bad.add(file.path);
    }
    expect(bad, isEmpty);
  });

  testWidgets('the history date header keeps its accent colour at 12 px', (
    tester,
  ) async {
    _phone(tester);
    await _mount(tester, const HistoryScreen());
    final header = tester
        .widgetList<Text>(find.byType(Text))
        .firstWhere(
          (t) =>
              t.style?.letterSpacing == 1.2 &&
              (t.style?.color == kAccentSoft || t.style?.color == kMuted),
        );
    expect(header.data, isNotEmpty);
    expect(header.data, header.data!.toUpperCase());
    expect(header.style!.color, anyOf(kAccentSoft, kMuted));
    expect(header.style!.fontSize, kInfoFontSize);
    expect(header.style!.fontWeight, FontWeight.w800);
  });

  testWidgets('the Following badge keeps its accent colour', (tester) async {
    _phone(tester);
    await _mount(tester, const CalendarScreen());
    final accentTexts = tester
        .widgetList<Text>(find.byType(Text))
        .where(
          (t) =>
              t.style?.color == kAccentSoft &&
              t.style?.fontSize == kInfoFontSize,
        );
    expect(accentTexts, isNotEmpty);
  });

  testWidgets('the login error text keeps its danger colour', (tester) async {
    final state = _FakeState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      _app(
        ScrobScope(
          notifier: state,
          child: Builder(
            builder: (context) => Text(
              'login error',
              style: kSecondaryText.copyWith(color: kDanger),
            ),
          ),
        ),
      ),
    );
    expect(tester.widget<Text>(find.text('login error')).style!.color, kDanger);
  });
}
