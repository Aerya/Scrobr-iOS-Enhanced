import 'package:flutter/semantics.dart' as semantics;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/history_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _HistoryState extends AppState {
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => {
    'results': [
      if (query?['type'] == null)
        for (var i = 1; i <= 3; i++)
          {
            'id': i,
            'watched_at': '2025-01-02T12:00:00Z',
            'media': {
              'type': 'episode',
              'show_title': 'Orbit',
              'title': 'Part $i',
              'season_number': 1,
              'episode_number': i,
            },
          },
    ],
  };
}

void main() {
  testWidgets('screen reader can expand and collapse an episode group', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = _HistoryState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const HistoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> activate(String action) async {
      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Orbit.*$action')),
      );
      node.owner!.performAction(node.id, semantics.SemanticsAction.tap);
      await tester.pumpAndSettle();
    }

    await activate('Expand');
    expect(find.byIcon(Icons.expand_less_rounded), findsOneWidget);
    await activate('Collapse');
    expect(find.bySemanticsLabel(RegExp('Orbit.*Expand')), findsOneWidget);
  });
}
