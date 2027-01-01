import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/list_detail_screen.dart';
import 'package:scrobr/screens/lists_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _State extends AppState {
  final deleted = <String>[];
  final patched = <(String, Object?)>[];
  final created = <Object?>[];
  int historyBumps = 0;
  int listBumps = 0;
  Completer<void>? hold;

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/lists') {
      return {
        'lists': [
          {'id': 3, 'name': 'Favourites', 'privacy_level': 'private'},
        ],
      };
    }
    if (path == '/lists/public') return {'lists': []};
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
    await hold?.future;
    deleted.add(path);
    return {};
  }

  @override
  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    await hold?.future;
    patched.add((path, body));
    return {};
  }

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    await hold?.future;
    created.add(body);
    return {'id': 4};
  }

  @override
  String? listSortFor(int listId) => null;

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

Future<_State> _openList(WidgetTester tester) async {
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
  return state;
}

void main() {
  for (final op in ['edit', 'delete']) {
    testWidgets('list $op still bumps after the screen is gone', (
      tester,
    ) async {
      final state = await _openList(tester);
      state.hold = Completer<void>();
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(op == 'edit' ? 'Edit list' : 'Delete list'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(op == 'edit' ? 'Save' : 'Delete'));
      await tester.pump();
      expect(state.listBumps, 0);
      // The screen goes away while the request is still in flight.
      await tester.pumpWidget(const SizedBox());
      state.hold!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(state.listBumps, 1);
    });
  }

  testWidgets('list item removal still bumps after the screen is gone', (
    tester,
  ) async {
    final state = await _openList(tester);
    state.hold = Completer<void>();
    // Long press opens the remove dialog.
    await tester.longPress(find.text('Example Movie').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    state.hold!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(state.listBumps, 1);
  });

  testWidgets('creating a list still bumps after the screen is gone', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = _State()..server = 'https://scrob.example';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const ListsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    state.hold = Completer<void>();
    await tester.tap(find.byTooltip('New list').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'New list');
    await tester.tap(find.text('Create'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    state.hold!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(state.listBumps, 1);
  });
  testWidgets(
    'deleting a list from the lists screen still bumps after it is gone',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = _State()..server = 'https://scrob.example';
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ScrobScope(notifier: state, child: const ListsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      state.hold = Completer<void>();
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete list'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      state.hold!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(state.listBumps, 1);
    },
  );
}
