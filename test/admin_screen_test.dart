import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/admin_screen.dart';

class _AdminState extends AppState {
  final patches = <String>[];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/admin/users') {
      return [
        {'id': 2, 'username': 'alice', 'email': 'a@example', 'is_admin': false},
        {'id': 3, 'username': 'bob', 'email': 'b@example', 'is_admin': true},
      ];
    }
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    patches.add(path);
    return {};
  }
}

Future<_AdminState> _open(WidgetTester tester) async {
  final state = _AdminState()
    ..server = 'https://scrob.example'
    ..me = {'id': 1, 'username': 'root', 'is_admin': true};
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const AdminScreen()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Users'));
  await tester.pumpAndSettle();
  return state;
}

/// Opens the action menu of the user named [username].
Future<void> _menuFor(WidgetTester tester, String username, String item) async {
  final row = find.ancestor(
    of: find.text(username),
    matching: find.byType(ListTile),
  );
  await tester.tap(
    find.descendant(of: row, matching: find.byType(PopupMenuButton<String>)),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('making an admin asks first and cancelling changes nothing', (
    tester,
  ) async {
    final state = await _open(tester);
    await _menuFor(tester, 'alice', 'Make admin');
    expect(state.patches, isEmpty);
    expect(find.text('Make admin?'), findsOneWidget);
    expect(
      find.textContaining('Give alice administrator access'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(state.patches, isEmpty);
    expect(find.text('Make admin?'), findsNothing);
  });

  testWidgets('confirming makes the user an admin', (tester) async {
    final state = await _open(tester);
    await _menuFor(tester, 'alice', 'Make admin');
    await tester.tap(find.widgetWithText(TextButton, 'Make admin'));
    await tester.pumpAndSettle();
    expect(state.patches, ['/admin/users/2/toggle-admin']);
  });

  testWidgets('removing an admin names the user and asks first', (
    tester,
  ) async {
    final state = await _open(tester);
    await _menuFor(tester, 'bob', 'Remove admin');
    expect(state.patches, isEmpty);
    expect(find.text('Remove admin?'), findsOneWidget);
    expect(
      find.text('bob will lose administrator access to this Scrob server.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Remove admin'));
    await tester.pumpAndSettle();
    expect(state.patches, ['/admin/users/3/toggle-admin']);
  });
}
