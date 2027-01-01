import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/l10n/strings.dart';
import 'package:scrobr/screens/library_screen.dart';
import 'package:scrobr/widgets/common.dart';

/// Library state whose second page fails.
class _LibState extends AppState {
  int calls = 0;
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    calls++;
    final page = query?['page'];
    if (page == 1) {
      return {
        'results': [
          for (var i = 0; i < 30; i++)
            {'tmdb_id': i, 'title': 'Movie $i', 'type': 'movie'},
        ],
        'total_pages': 3,
      };
    }
    throw ApiException(0, 'Request timed out');
  }
}

void main() {
  testWidgets('a failed second page keeps the rows and offers one Retry row', (
    tester,
  ) async {
    final state = _LibState()..server = 'https://scrob.example';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const LibraryScreen()),
      ),
    );
    // Page 1 renders 30 tiles; the failed page-2 call is triggered by scroll.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Movie '), findsWidgets);
    final callsAfterPage1 = state.calls;

    // Scroll to the end: the second page is requested and fails.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.calls, callsAfterPage1 + 1);

    // The loaded rows are still there, with one compact Retry row.
    expect(find.textContaining('Movie '), findsWidgets);
    expect(find.byType(LoadMoreErrorRow), findsOneWidget);
    expect(find.text("Couldn't load more"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    // Scrolling further must not trigger automatic retries.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.calls, callsAfterPage1 + 1);

    // Tapping Retry asks for the failed page again.
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.calls, callsAfterPage1 + 2);
  });

  test('the new row is translated in French', () {
    AppStrings.languageCode = 'fr';
    addTearDown(() => AppStrings.languageCode = 'en');
    expect(tr("Couldn't load more"), isNot("Couldn't load more"));
  });
}
