import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/theme.dart';
import 'package:scrobr/l10n/strings.dart';
import 'package:scrobr/screens/history_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BulkState extends AppState {
  final posts = <(String, Object?)>[];
  final deletes = <String>[];
  final bulkErrors = <String, Object>{};
  Set<int> failingIds = {};
  Set<int> deleteFails = {};
  int historyBumps = 0;
  List<Map<String, dynamic>> events = [
    for (var i = 1; i <= 3; i++)
      {
        'id': i,
        'watched_at': '2025-01-02T12:00:00Z',
        'media': {'type': 'movie', 'title': 'Movie $i', 'tmdb_id': i},
      },
  ];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/history') return {'results': events, 'total_pages': 1};
    return {};
  }

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    final error = bulkErrors[path];
    if (error != null) throw error;
    final ids = (body as Map)['ids'] as List;
    if (ids.any(failingIds.contains)) throw ApiException(500, 'boom');
    posts.add((path, body));
    return {'status': 'ok'};
  }

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    if (deleteFails.any((id) => path.endsWith('/history/event/$id'))) {
      throw ApiException(500, 'boom');
    }
    deletes.add(path);
    return {'status': 'ok'};
  }

  @override
  void bumpHistory() {
    historyRevision++;
    historyBumps++;
  }
}

Future<_BulkState> _open(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final state = _BulkState()..server = 'https://scrob.example';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const HistoryScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> _select(WidgetTester tester, int n) async {
  await tester.tap(find.byTooltip('Select history'));
  await tester.pumpAndSettle();
  for (var i = 0; i < n; i++) {
    await tester.tap(find.byType(Checkbox).at(i));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Delete asks with the count and danger styling first', (
    tester,
  ) async {
    final state = await _open(tester);
    await _select(tester, 2);
    expect(find.text('Change date'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 entries?'), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
    final confirmText = tester.widget<Text>(
      find.descendant(
        of: find.widgetWithText(TextButton, 'Delete').last,
        matching: find.byType(Text),
      ),
    );
    expect(confirmText.style?.color, kDanger);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(state.posts, isEmpty);
    expect(state.deletes, isEmpty);
    expect(find.text('2 selected'), findsOneWidget);
  });

  testWidgets('confirming Delete uses the bulk endpoint and clears selection', (
    tester,
  ) async {
    final state = await _open(tester);
    await _select(tester, 2);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.posts, hasLength(1));
    expect(state.posts.single.$1, '/history/events/delete');
    expect(state.posts.single.$2, {
      'ids': [1, 2],
    });
    expect(state.deletes, isEmpty);
    expect(state.historyBumps, 1);
    expect(find.text('Deleted 2 entries'), findsOneWidget);
    expect(find.text('Change date'), findsNothing);
  });

  testWidgets(
    'partial failure keeps the failed entry selected and reports both counts',
    (tester) async {
      final state = await _open(tester)
        ..bulkErrors['/history/events/delete'] = ApiException(404, 'no')
        ..deleteFails = {2};
      await _select(tester, 2);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Entry 1 was deleted, entry 2 failed and stays selected for a retry.
      expect(state.deletes, ['/history/event/1']);
      expect(find.text('Deleted 1 of 2 entries'), findsOneWidget);
      expect(find.text('1 selected'), findsOneWidget);
      expect(find.text('Change date'), findsOneWidget);
    },
  );

  testWidgets(
    'a failed chunk keeps its entries selected and reports both counts',
    (tester) async {
      final state = await _open(tester)
        ..failingIds = {2};
      await _select(tester, 2);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.posts, isEmpty);
      expect(find.text('Deleted 0 of 2 entries'), findsOneWidget);
      expect(find.text('2 selected'), findsOneWidget);
    },
  );

  testWidgets('an older server falls back to per-item deletes', (tester) async {
    final state = await _open(tester)
      ..bulkErrors['/history/events/delete'] = ApiException(404, 'no');
    await _select(tester, 2);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.deletes, ['/history/event/1', '/history/event/2']);
    expect(find.text('Deleted 2 entries'), findsOneWidget);
    expect(find.text('Change date'), findsNothing);
  });

  testWidgets('Change date opens the pickers and posts the bulk redate', (
    tester,
  ) async {
    final state = await _open(tester);
    await _select(tester, 2);
    await tester.tap(find.text('Change date'));
    await tester.pumpAndSettle();
    // The date picker is open; confirm it.
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.posts, hasLength(1));
    final (path, body) = state.posts.single;
    expect(path, '/history/events/redate');
    final map = body as Map;
    expect(map['ids'], [1, 2]);
    expect(map['watched_at'], isA<String>());
    expect(map['watched_at'] as String, endsWith('Z'));
    expect(state.historyBumps, 1);
    expect(find.text('Changed the date of 2 entries'), findsOneWidget);
  });

  testWidgets(
    'an older server is told it needs Scrob 2.45 and nothing changes',
    (tester) async {
      final state = await _open(tester)
        ..bulkErrors['/history/events/redate'] = ApiException(405, 'no');
      await _select(tester, 2);
      await tester.tap(find.text('Change date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.posts, isEmpty);
      expect(state.historyBumps, 0);
      expect(find.text('2 selected'), findsOneWidget);
      expect(
        find.text('Changing dates needs Scrob 2.45 or later.'),
        findsOneWidget,
      );
    },
  );

  test('the French catalog covers the new strings', () {
    AppStrings.languageCode = 'fr';
    expect(tr('Change date'), 'Changer la date');
    expect(
      tr('Changing dates needs Scrob 2.45 or later.'),
      'Le changement de date nécessite Scrob 2.45 ou une version ultérieure.',
    );
    expect(tr('Delete {0} entries?', [3]), 'Supprimer 3 entrées ?');
    AppStrings.languageCode = 'en';
  });
}
