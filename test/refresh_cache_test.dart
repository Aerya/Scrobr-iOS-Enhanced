import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/timing.dart';
import 'package:scrobr/screens/library_screen.dart';
import 'package:scrobr/screens/lists_screen.dart';

class _LibState extends AppState {
  final calls = <(String, Map<String, dynamic>?, Duration?)>[];
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? ttl,
  ]) async {
    calls.add((path, query, ttl));
    return {
      'results': [
        for (var i = 0; i < 30; i++)
          {'tmdb_id': i, 'title': 'Orbit $i', 'type': 'movie'},
      ],
      'total_pages': 3,
    };
  }
}

class _ListsState extends AppState {
  final calls = <(String, Map<String, dynamic>?, Duration?)>[];
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? ttl,
  ]) async {
    calls.add((path, query, ttl));
    return {
      'lists': [
        {'id': 1, 'name': 'Watch later', 'privacy_level': 'private'},
      ],
    };
  }
}

Future<void> _pump(WidgetTester tester, Widget screen, AppState state) async {
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: screen),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets(
    'Library pull-to-refresh bypasses the cache and stores the result',
    (tester) async {
      final state = _LibState()..server = 'https://scrob.example';
      addTearDown(state.dispose);
      await _pump(tester, const LibraryScreen(), state);
      expect(state.calls, hasLength(1));
      expect(state.calls.first.$3, libraryCacheTtl);

      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await refresh.onRefresh();
      await tester.pump();
      // The pull asks for a fresh fetch (zero ttl) of page one, with the same
      // query, and stores it for the next open.
      expect(state.calls, hasLength(2));
      expect(state.calls.last.$1, state.calls.first.$1);
      expect(state.calls.last.$2, state.calls.first.$2);
      expect(state.calls.last.$3, Duration.zero);

      // Page two loaded by scrolling after the pull is fetched from the
      // server too, never from the old cache.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(state.calls, hasLength(3));
      expect(state.calls.last.$2?['page'], 2);
      expect(state.calls.last.$3, Duration.zero);
    },
  );

  testWidgets(
    'Lists pull-to-refresh bypasses the cache and stores the result',
    (tester) async {
      final state = _ListsState()..server = 'https://scrob.example';
      addTearDown(state.dispose);
      await _pump(tester, const ListsScreen(), state);
      expect(state.calls, hasLength(1));
      expect(state.calls.first.$3, listCacheTtl);

      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await refresh.onRefresh();
      await tester.pump();
      expect(state.calls, hasLength(2));
      expect(state.calls.last.$3, Duration.zero);
    },
  );
}
