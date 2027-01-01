import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/lists_screen.dart';

class _ListsState extends AppState {
  final deleted = <String>[];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => {
    'lists': [
      {'id': 1, 'name': 'Watch later', 'privacy_level': 'private'},
      {'id': 2, 'name': 'Favourites', 'privacy_level': 'public'},
    ],
  };

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    deleted.add(path);
    return {};
  }

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async => {'id': 99};

  // The real bump clears the response cache, which needs init()'s prefs.
  @override
  void bumpLists() => listRevision++;
}

Future<_ListsState> _open(WidgetTester tester) async {
  final state = _ListsState()..server = 'https://scrob.example';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const ListsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> _startSelecting(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Select lists'));
  await tester.pumpAndSettle();
}

Future<void> _selectList(WidgetTester tester, String name) async {
  await tester.tap(find.text(name));
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('bulk delete is enabled only while lists are selected', (
    tester,
  ) async {
    await _open(tester);
    await _startSelecting(tester);
    TextButton deleteButton() =>
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'Delete'));
    expect(deleteButton().onPressed, isNull);
    await _selectList(tester, 'Watch later');
    expect(deleteButton().onPressed, isNotNull);
    await _selectList(tester, 'Watch later');
    expect(deleteButton().onPressed, isNull);
  });

  testWidgets('bulk delete asks first and cancelling keeps the selection', (
    tester,
  ) async {
    final state = await _open(tester);
    await _startSelecting(tester);
    await _selectList(tester, 'Watch later');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 1 lists?'), findsOneWidget);
    expect(find.text('This cannot be undone.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(state.deleted, isEmpty);
    expect(find.text('1 selected'), findsOneWidget);
    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Delete'),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('confirming bulk delete removes the selected lists', (
    tester,
  ) async {
    final state = await _open(tester);
    await _startSelecting(tester);
    await _selectList(tester, 'Watch later');
    await _selectList(tester, 'Favourites');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 lists?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(state.deleted, ['/lists/1', '/lists/2']);
    expect(find.text('Deleted 2 lists'), findsOneWidget);
    expect(find.byTooltip('Select lists'), findsOneWidget);
  });

  testWidgets('single-list delete reports it without an undo action', (
    tester,
  ) async {
    final state = await _open(tester);
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(state.deleted, ['/lists/1']);
    expect(find.text('List deleted'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(find.byType(SnackBarAction), findsNothing);
  });
}
