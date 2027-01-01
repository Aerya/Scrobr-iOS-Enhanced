import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/theme.dart';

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
  });
}
