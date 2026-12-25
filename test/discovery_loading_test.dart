import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/discover_screen.dart';

class _State extends AppState {
  final slow = Completer<dynamic>();
  final paths = <String>[];
  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? ttl,
  ]) async {
    paths.add(path);
    if (path == '/media/streaming') return slow.future;
    if (path == '/media/trending/movies')
      return {
        'results': [
          {'title': 'Orbit', 'type': 'movie'},
        ],
      };
    return null;
  }
}

void main() {
  testWidgets(
    'Discover paints before streaming finishes and only requests visited tabs',
    (tester) async {
      final state = _State();
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ScrobScope(notifier: state, child: const DiscoverScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(state.paths, hasLength(8));
      expect(state.paths, isNot(contains('/media/trending/shows')));
      expect(find.text('Trending Movies'), findsOneWidget);
      expect(state.slow.isCompleted, isFalse);
      await tester.tap(find.text('Shows').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(state.paths, contains('/media/trending/shows'));
      expect(
        state.paths.where((s) => s == '/media/trending/trailers'),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox());
      state.slow.complete(null);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
