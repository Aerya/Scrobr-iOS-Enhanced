import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/explore_screen.dart';

class _ExploreState extends AppState {
  Map<String, dynamic>? last;
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? ttl,
  ]) async {
    last = query;
    return {'results': []};
  }
}

void main() {
  for (final mode in [null, 'in', 'out']) {
    testWidgets('dropped titles with filter $mode', (tester) async {
      final state = _ExploreState()
        ..settings = mode == null ? {} : {'view_modes': {}};
      addTearDown(state.dispose);
      await tester.pumpWidget(
        ScrobScope(
          notifier: state,
          child: const MaterialApp(home: ExploreScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.last!.containsKey('dropped'), isFalse);
      await tester.tap(find.byTooltip('Explore filters'));
      await tester.pumpAndSettle();
      if (mode == null) {
        expect(find.text('Exclude dropped'), findsNothing);
        return;
      }
      final option = find.text(
        mode == 'in' ? 'Only dropped' : 'Exclude dropped',
      );
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      await tester.tap(option);
      final apply = find.text('Apply filters');
      await tester.ensureVisible(apply);
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(state.last!['dropped'], [mode]);
    });
  }
}
