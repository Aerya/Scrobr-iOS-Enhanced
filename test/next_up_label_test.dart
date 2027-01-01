import 'package:flutter/semantics.dart' as semantics;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/next_up_label.dart';
import 'package:scrobr/l10n/fr.dart' as fr;
import 'package:scrobr/l10n/strings.dart';
import 'package:scrobr/screens/shelf_screen.dart';
import 'package:scrobr/widgets/common.dart';
import 'package:scrobr/widgets/up_next_tile.dart';

const _episode = {
  'title': 'The cadence',
  'type': 'episode',
  'season_number': 3,
  'episode_number': 1,
  'show_title': 'Orbit',
};

Future<void> _mount(WidgetTester tester, Widget child) async {
  final state = AppState();
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: state,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

UpNextTile _tile({String? statusLabel, String? subtitle = 'The cadence'}) =>
    UpNextTile(
      title: 'Orbit',
      posterUrl: null,
      episodeCode: 'S03E01',
      statusLabel: statusLabel,
      subtitle: subtitle,
      onTap: () {},
      onCheck: () async {},
    );

/// Pumps [child] on a 360 dp wide surface at [scale] text size, with the app
/// strings in [language].
Future<void> _mountTile(
  WidgetTester tester,
  Widget child, {
  double scale = 1,
  String language = 'en',
}) async {
  AppStrings.languageCode = language;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  final state = AppState();
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: state,
        child: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 800),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(body: child),
        ),
      ),
    ),
  );
}

void main() {
  tearDown(() {
    AppStrings.languageCode = 'en';
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
  });

  test('only the two server statuses become text, in both languages', () {
    expect(nextUpLabelText('new_season'), 'New season');
    expect(nextUpLabelText('season_finale'), 'Season finale');
    expect(nextUpLabelText(null), isNull);
    expect(nextUpLabelText(''), isNull);
    expect(nextUpLabelText('cancelled'), isNull);
    expect(nextUpLabelText(7), isNull);
    AppStrings.languageCode = 'fr';
    expect(nextUpLabelText('new_season'), 'Nouvelle saison');
    expect(nextUpLabelText('season_finale'), 'Finale de saison');
    expect(fr.frenchMessages['New season'], 'Nouvelle saison');
    expect(fr.frenchMessages['Season finale'], 'Finale de saison');
  });

  test('a status belongs to one episode only', () {
    final tagged = tagNextUpLabel({
      ..._episode,
      'next_up_label': 'season_finale',
    });
    expect(tagNextUpLabel(_episode), same(_episode));
    // Same episode: the status stays.
    expect(keepNextUpLabelFor({...tagged})['next_up_label'], 'season_finale');
    // The row moved to the next episode after a check: quiet.
    final moved = keepNextUpLabelFor({...tagged, 'episode_number': 2});
    expect(moved['next_up_label'], isNull);
    expect(moved['episode_number'], 2);
    // A new season, with no tag at all (a cached row): quiet as well.
    expect(
      keepNextUpLabelFor({
        ..._episode,
        'next_up_label': 'new_season',
      })['next_up_label'],
      isNull,
    );
  });

  testWidgets('card shows the status in its secondary line and reads it', (
    tester,
  ) async {
    await _mount(
      tester,
      MediaCard(
        item: {..._episode, 'next_up_label': 'new_season'},
        onTap: () {},
      ),
    );
    expect(find.text('S3E1 · New season · The cadence'), findsOneWidget);
    // Still one short secondary line, not a banner.
    expect(tester.getSize(find.textContaining('S3E1')).height, lessThan(24));
    final node = tester.getSemantics(find.bySemanticsLabel(RegExp('^Orbit')));
    expect(node.label, contains('New season'));
  });

  testWidgets('card stays quiet without, or with an unknown, status', (
    tester,
  ) async {
    await _mount(tester, MediaCard(item: _episode, onTap: () {}));
    expect(find.text('S3E1 · The cadence'), findsOneWidget);
    expect(find.textContaining('season'), findsNothing);

    await _mount(
      tester,
      MediaCard(
        item: {..._episode, 'next_up_label': 'something_else'},
        onTap: () {},
      ),
    );
    expect(find.text('S3E1 · The cadence'), findsOneWidget);
  });

  testWidgets('a status never pushes the card past 200% text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1125, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final state = AppState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(
          notifier: state,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(375, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: ListView(
                children: [
                  MediaCard(
                    item: {..._episode, 'next_up_label': 'season_finale'},
                    width: 124,
                    onTap: () {},
                  ),
                  MediaCard(
                    item: {
                      ..._episode,
                      'episode_number': 2,
                      'next_up_label': 'season_finale',
                    },
                    width: 100,
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Season finale'), findsWidgets);
  });

  testWidgets('home tile reads the status with its label, once', (
    tester,
  ) async {
    await _mount(tester, _tile(statusLabel: 'New season'));
    expect(find.text('New season'), findsOneWidget);
    // The status line is excluded from semantics; the tile's own label has
    // the status once.
    expect(find.bySemanticsLabel(RegExp('^New season')), findsNothing);
    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('^Orbit\. Open next episode')),
    );
    final label = node.label;
    expect(label, contains('New season'));
    expect('New season'.allMatches(label).length, 1);
    // The tile keeps its tap action and the "Mark watched" button is
    // reachable with its own tap action.
    expect(
      node.getSemanticsData().hasAction(semantics.SemanticsAction.tap),
      isTrue,
    );
    final mark = tester.getSemantics(find.byTooltip('Mark watched'));
    expect(
      mark.getSemanticsData().hasAction(semantics.SemanticsAction.tap),
      isTrue,
    );
    // The status is a plain line of text above the title, not a chip next to
    // the episode code.
    expect(
      find.descendant(
        of: find.byType(UpNextTile),
        matching: find.byType(TagChip),
      ),
      findsNothing,
    );
    expect(find.byType(NextUpStatusLine), findsOneWidget);
    final status = tester.getRect(find.text('New season'));
    final title = tester.getRect(find.text('Orbit'));
    expect(status.bottom, lessThanOrEqualTo(title.top));
    final code = tester.getRect(find.text('S03E01'));
    expect(code.top, greaterThanOrEqualTo(title.bottom));
  });

  testWidgets('home tile status stays a line at 360 dp and 130% text', (
    tester,
  ) async {
    Future<void> check(String language, double scale, String status) async {
      await _mountTile(
        tester,
        _tile(statusLabel: status),
        scale: scale,
        language: language,
      );
      final statusRect = tester.getRect(find.text(status));
      final titleRect = tester.getRect(find.text('Orbit'));
      expect(
        statusRect.height,
        lessThan(1.5 * 12 * scale),
        reason: '"$status" wraps at $scale',
      );
      expect(
        statusRect.bottom,
        lessThanOrEqualTo(titleRect.top),
        reason: '"$status" is not above the title',
      );
      expect(tester.takeException(), isNull);
    }

    for (final status in ['New season', 'Season finale']) {
      await check('en', 1, status);
      await check('en', 1.3, status);
    }
    for (final status in ['Nouvelle saison', 'Finale de saison']) {
      await check('fr', 1, status);
      await check('fr', 1.3, status);
    }
  });

  testWidgets('home tile status keeps the height of a one-line title', (
    tester,
  ) async {
    await _mountTile(tester, _tile(subtitle: null));
    final withoutHeight = tester.getSize(find.byType(UpNextTile)).height;
    await _mountTile(tester, _tile(statusLabel: 'New season', subtitle: null));
    final withHeight = tester.getSize(find.byType(UpNextTile)).height;
    expect(withHeight, withoutHeight);
  });

  testWidgets('home tile status leaves the episode code and name row alone', (
    tester,
  ) async {
    await _mountTile(tester, _tile());
    final code = tester.getRect(find.text('S03E01'));
    final name = tester.getRect(find.text('The cadence'));
    await _mountTile(tester, _tile(statusLabel: 'New season'));
    final codeWith = tester.getRect(find.text('S03E01'));
    final nameWith = tester.getRect(find.text('The cadence'));
    // The code and the episode name share one row.
    expect((nameWith.center.dy - codeWith.center.dy).abs(), lessThan(6));
    // The status takes no space from the episode name.
    expect(nameWith.left, name.left);
    expect(nameWith.width, name.width);
    expect(codeWith.left, code.left);
  });

  testWidgets('home tile without a status is unchanged', (tester) async {
    await _mount(tester, _tile());
    expect(
      find.bySemanticsLabel(RegExp('^Orbit\. Open next episode')),
      findsOneWidget,
    );
    expect(
      tester
          .getSemantics(find.byTooltip('Mark watched'))
          .getSemanticsData()
          .hasAction(semantics.SemanticsAction.tap),
      isTrue,
    );
  });

  group('Next Up list row', () {
    Future<void> open(
      WidgetTester tester,
      List<Map<String, dynamic>> items,
    ) async {
      final state = _NextUpState(items);
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ScrobScope(notifier: state, child: const NextUpScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the status line and reads it with the row', (
      tester,
    ) async {
      await open(tester, [
        {..._episode, 'next_up_label': 'new_season'},
      ]);
      expect(find.text('New season'), findsOneWidget);
      // The subtitle carries only the episode code and the show title; the
      // status appears once, as the gold line above the title.
      expect(find.text('S3E1 · Orbit'), findsOneWidget);
      expect(find.byType(NextUpStatusLine), findsOneWidget);
      expect(
        tester.getRect(find.text('New season')).bottom,
        lessThanOrEqualTo(tester.getRect(find.text('Orbit')).top),
      );
      // The status line is part of the row's readable content, once: the
      // subtitle under it no longer repeats the status.
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Orbit\b.*S3E1 · Orbit', dotAll: true)),
      );
      expect(node.label, contains('New season'));
      expect('New season'.allMatches(node.label).length, 1);
      expect(find.bySemanticsLabel(RegExp('New season')), findsOneWidget);
    });

    testWidgets('the Next Up row keeps its tap, watch and menu actions', (
      tester,
    ) async {
      await open(tester, [
        {..._episode, 'next_up_label': 'new_season', 'show_id': 44},
      ]);
      final row = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Orbit\b.*S3E1 · Orbit', dotAll: true)),
      );
      expect(
        row.getSemanticsData().hasAction(semantics.SemanticsAction.tap),
        isTrue,
      );
      final mark = tester.getSemantics(find.byTooltip('Mark watched'));
      expect(
        mark.getSemanticsData().hasAction(semantics.SemanticsAction.tap),
        isTrue,
      );
      final menu = tester.getSemantics(find.byTooltip('Show menu'));
      expect(
        menu.getSemanticsData().hasAction(semantics.SemanticsAction.tap),
        isTrue,
      );
    });

    testWidgets('an item without a status has neither line nor text', (
      tester,
    ) async {
      await open(tester, [
        {..._episode, 'next_up_label': null},
        {..._episode, 'episode_number': 2},
      ]);
      expect(find.text('New season'), findsNothing);
      expect(find.text('Season finale'), findsNothing);
      expect(find.byType(NextUpStatusLine), findsNothing);
      expect(find.text('S3E1 · Orbit'), findsOneWidget);
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Orbit\b.*S3E1 · Orbit', dotAll: true)),
      );
      expect(node.label, isNot(contains('New season')));
      expect(find.bySemanticsLabel(RegExp('New season')), findsNothing);
    });
  });
}

class _NextUpState extends AppState {
  _NextUpState(this.items);

  final List<Map<String, dynamic>> items;

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => {'next_up': items};
}
