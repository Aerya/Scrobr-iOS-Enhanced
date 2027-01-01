import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/actions.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/collect_date.dart';

class _CollectState extends AppState {
  final posts = <(String, Object?)>[];
  final deletes = <(String, Map<String, dynamic>?)>[];

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    posts.add((path, body));
    return {};
  }

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    deletes.add((path, query));
    return {};
  }
}

const _movie = {'type': 'movie', 'tmdb_id': 5, 'title': 'Orbit'};
const _show = {'type': 'series', 'tmdb_id': 7, 'title': 'Signal'};

Future<_CollectState> _mount(
  WidgetTester tester, {
  Map<String, dynamic> media = _movie,
}) async {
  final state = _CollectState();
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: state,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => toggleCollect(context, media),
              child: const Text('Collect'),
            ),
          ),
        ),
      ),
    ),
  );
  return state;
}

Map<String, dynamic> _bodyOf(_CollectState state, String path) =>
    state.posts.firstWhere((p) => p.$1 == path).$2! as Map<String, dynamic>;

void main() {
  test('a picked day is local noon expressed in UTC', () {
    final pick = CollectedOnDate(DateTime(2024, 3, 7));
    final raw = collectedAtValue(pick)!;
    final parsed = DateTime.parse(raw);
    expect(raw, endsWith('Z'));
    expect(parsed.isUtc, isTrue);
    final local = parsed.toLocal();
    expect((local.year, local.month, local.day), (2024, 3, 7));
    expect((local.hour, local.minute), (12, 0));
  });

  test('today and cancelled send no explicit date', () {
    expect(collectedAtValue(const CollectedToday()), isNull);
    expect(collectedAtValue(const CollectedCancelled()), isNull);
    expect(
      isSameLocalDay(DateTime(2024, 3, 7, 23, 59), DateTime(2024, 3, 7, 0, 1)),
      isTrue,
    );
    expect(isSameLocalDay(DateTime(2024, 3, 8), DateTime(2024, 3, 7)), isFalse);
  });

  testWidgets('dismissing the sheet sends nothing, for a movie and a show', (
    tester,
  ) async {
    for (final media in [_movie, _show]) {
      final state = await _mount(tester, media: media);
      await tester.tap(find.text('Collect'));
      await tester.pumpAndSettle();
      expect(find.text('Collected on'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Pick a date'), findsOneWidget);
      // Tap the barrier above the sheet to dismiss it.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(state.posts, isEmpty);
      expect(state.deletes, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    }
  });

  testWidgets('cancelling the date picker sends nothing', (tester) async {
    final state = await _mount(tester);
    await tester.tap(find.text('Collect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick a date'));
    await tester.pumpAndSettle();
    // The existing date picker opened, with its default Cancel text.
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(state.posts, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Today collects without collected_at (movie and show)', (
    tester,
  ) async {
    for (final media in [_movie, _show]) {
      final state = await _mount(tester, media: media);
      await tester.tap(find.text('Collect'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      final path = media == _show ? '/media/collect-show' : '/media/collect';
      expect(state.posts.where((p) => p.$1 == path), hasLength(1));
      final body = _bodyOf(state, path);
      expect(body.containsKey('collected_at'), isFalse);
      expect(body['tmdb_id'], media == _show ? 7 : 5);
    }
  });

  testWidgets('picking today\'s date behaves like Today (no collected_at)', (
    tester,
  ) async {
    final now = DateTime.now();
    final media = _movie;
    final state = _CollectState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(
          notifier: state,
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  final pick = await pickCollectedOn(
                    context,
                    now: now,
                    pickDate: (_, initial) async => now,
                  );
                  await state.post('/media/collect', {
                    'collected_at': ?collectedAtValue(pick),
                  });
                },
                child: const Text('Collect'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Collect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick a date'));
    await tester.pumpAndSettle();
    final body = _bodyOf(state, '/media/collect');
    expect(body.containsKey('collected_at'), isFalse);
    expect(media['type'], 'movie');
  });

  testWidgets(
    'a picked past day is sent at local noon, in UTC (movie and show)',
    (tester) async {
      final now = DateTime(2024, 3, 10, 16, 30);
      final picked = DateTime(2024, 3, 7);
      for (final path in ['/media/collect', '/media/collect-show']) {
        final state = _CollectState();
        addTearDown(state.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: ScrobScope(
              notifier: state,
              child: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      final pick = await pickCollectedOn(
                        context,
                        now: now,
                        pickDate: (_, initial) async => picked,
                      );
                      await state.post(path, {
                        'collected_at': ?collectedAtValue(pick),
                      });
                    },
                    child: const Text('Collect'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Collect'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pick a date'));
        await tester.pumpAndSettle();
        final body = _bodyOf(state, path);
        final raw = body['collected_at'] as String?;
        expect(raw, isNotNull);
        expect(raw, collectedAtValue(CollectedOnDate(picked)));
        final parsed = DateTime.parse(raw!);
        expect(parsed.isUtc, isTrue);
        final local = parsed.toLocal();
        expect((local.year, local.month, local.day), (2024, 3, 7));
        expect((local.hour, local.minute), (12, 0));
      }
    },
  );
}
