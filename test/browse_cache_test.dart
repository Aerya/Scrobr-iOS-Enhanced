import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/timing.dart';
import 'package:scrobr/screens/browse_screen.dart';

class _BrowseState extends AppState {
  final calls = <(String, Map<String, dynamic>?, Duration?)>[];
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? ttl,
  ]) async {
    calls.add((path, query, ttl));
    return {'results': []};
  }
}

void main() {
  testWidgets(
    'See all shares the Discover cache key and refresh forces a fetch',
    (tester) async {
      final state = _BrowseState();
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ScrobScope(
            notifier: state,
            child: BrowseScreen.trending(type: 'movie'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.calls.single, (
        '/media/trending/movies',
        null,
        discoverCacheTtl,
      ));
      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await refresh.onRefresh();
      await tester.pumpAndSettle();
      expect(state.calls.last, ('/media/trending/movies', null, Duration.zero));
    },
  );
}
