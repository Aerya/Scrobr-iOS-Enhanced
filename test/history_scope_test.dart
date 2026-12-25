import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/history_scope.dart';
import 'package:scrobr/screens/history_screen.dart';

class _LegacyServer extends AppState {
  Map<String, dynamic>? query;

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? params,
    Duration? cacheTtl,
  ]) async {
    query = params;
    return {
      'results': [
        {
          'id': 5,
          'media': {'type': 'movie', 'title': 'Unrelated'},
        },
      ],
    };
  }
}

void main() {
  test('a scope must match both kind and identity, including season zero', () {
    const show = HistoryScope.show(7, 'Orbit');
    const season = HistoryScope.show(7, 'Specials', season: 0);
    const list = HistoryScope.list(7, 'Watchlist');
    expect(show.query, {'show_tmdb_id': 7});
    expect(season.query, {'show_tmdb_id': 7, 'season': 0});
    expect(list.query, {'list_id': 7});
    expect(
      show.matches({'kind': 'show', ...show.query, 'season': null}),
      isTrue,
    );
    expect(season.matches({'kind': 'show', ...season.query}), isTrue);
    expect(season.matches({'kind': 'show', ...show.query}), isFalse);
    expect(list.matches({'kind': 'list', ...list.query}), isTrue);
    expect(list.matches({'kind': 'list', 'list_id': 1}), isFalse);
    expect(list.matches({'kind': 'show', ...list.query}), isFalse);
  });

  testWidgets('a server ignoring filters never exposes unrelated events', (
    tester,
  ) async {
    final app = _LegacyServer();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(
          notifier: app,
          child: const HistoryScreen(
            scope: HistoryScope.show(7, 'Orbit', season: 2),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(app.query, {
      'page': 1,
      'page_size': 30,
      'show_tmdb_id': 7,
      'season': 2,
    });
    expect(find.text('Unrelated'), findsNothing);
    expect(find.textContaining('Scrob 2.41'), findsOneWidget);
  });
}
