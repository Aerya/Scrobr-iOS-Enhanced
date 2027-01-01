import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/history_screen.dart';
import 'package:scrobr/screens/list_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _State extends AppState {
  final deleted = <String>[];
  final patched = <(String, Object?)>[];
  int historyBumps = 0;
  int listBumps = 0;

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
            'id': 5,
            'watched_at': '2025-01-02T12:00:00Z',
            'media': {'type': 'movie', 'title': 'Example Movie', 'tmdb_id': 7},
          },
        ],
      };
    }
    if (path == '/lists/3') {
      return {
        'id': 3,
        'name': 'Favourites',
        'is_owner': true,
        'description': '',
        'privacy_level': 'private',
        'items': [
          {
            'id': 11,
            'media': {'type': 'movie', 'title': 'Example Movie', 'tmdb_id': 7},
          },
        ],
      };
    }
    return {};
  }

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    deleted.add(path);
    return {};
  }

  @override
  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    patched.add((path, body));
    return {};
  }

  // The real list sort reads init()'s prefs; this fake has none.
  @override
  String? listSortFor(int listId) => null;

  // The real bumps clear the response cache, which needs init()'s prefs.
  @override
  void bumpHistory() {
    historyRevision++;
    historyBumps++;
  }

  @override
  void bumpLists() {
    listRevision++;
    listBumps++;
  }
}

Future<_State> _openHistory(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final state = _State()..server = 'https://scrob.example';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const HistoryScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

void main() {
  testWidgets('deleting a history entry bumps the history revision', (
    tester,
  ) async {
    final state = await _openHistory(tester);
    expect(state.historyBumps, 0);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete entry'));
    await tester.pumpAndSettle();
    expect(state.deleted, ['/history/event/5']);
    expect(state.historyBumps, 1);
  });

  testWidgets('unwatching from history bumps the history revision', (
    tester,
  ) async {
    final state = await _openHistory(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unwatch title'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unwatch'));
    await tester.pumpAndSettle();
    expect(state.deleted, ['/history/item']);
    expect(state.historyBumps, 1);
  });

  testWidgets('editing a list bumps the list revision', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = _State()..server = 'https://scrob.example';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(
          notifier: state,
          child: const ListDetailScreen(listId: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(state.listBumps, 0);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.patched.single.$1, '/lists/3');
    expect(state.listBumps, 1);
  });

  testWidgets('deleting a list bumps the list revision', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = _State()..server = 'https://scrob.example';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(
          notifier: state,
          child: const ListDetailScreen(listId: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(state.deleted, ['/lists/3']);
    expect(state.listBumps, 1);
  });
}
