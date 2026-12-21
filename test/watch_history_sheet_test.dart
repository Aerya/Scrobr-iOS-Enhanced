import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/app_time.dart';
import 'package:scrobr/widgets/watch_history_sheet.dart';

class _Account extends AppState {
  int reads = 0;
  final writes = <Object?>[];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    expect(path, '/history/item-events');
    expect(query, {'media_type': 'movie', 'tmdb_id': 7});
    reads++;
    return {'events': []};
  }

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    expect(path, '/history');
    writes.add(body);
    return {};
  }
}

Future<_Account> _tap(
  WidgetTester tester,
  bool? oneClick, {
  bool watched = false,
}) async {
  final account = _Account()
    ..settings = {if (oneClick != null) 'one_click_watched': oneClick};
  addTearDown(account.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: account,
        child: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await watchFromDetail(context, {
                  'type': 'movie',
                  'tmdb_id': 7,
                  'watched': watched,
                });
              },
              child: const Text('Watch'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Watch'));
  await tester.pumpAndSettle();
  return account;
}

void main() {
  for (final enabled in [null, true]) {
    testWidgets('direct first watch for one_click_watched=$enabled', (
      tester,
    ) async {
      final account = await _tap(tester, enabled);
      expect(account.reads, 0);
      expect(account.writes.single, {
        'media_type': 'movie',
        'tmdb_id': 7,
        'completed': true,
      });
    });
  }

  testWidgets('disabled one-click waits for an explicit play', (tester) async {
    final account = await _tap(tester, false);
    expect(account.writes, isEmpty);
    expect(find.text('No plays yet'), findsOneWidget);
    await tester.tap(find.text('Watched now'));
    await tester.pumpAndSettle();
    expect(account.writes, hasLength(1));
  });

  testWidgets('a second tap offers a rewatch without deleting history', (
    tester,
  ) async {
    final account = await _tap(tester, true, watched: true);
    expect(account.reads, 1);
    expect(account.writes, isEmpty);
    expect(find.text('Mark unwatched'), findsOneWidget);
    await tester.tap(find.text('Add a rewatch now'));
    await tester.pumpAndSettle();
    expect(account.writes, hasLength(1));
  });

  test('a selected watch time uses the configured zone', () {
    addTearDown(() => AppTime.initialize(null));
    AppTime.initialize('Asia/Kolkata');
    expect(
      AppTime.wallTime(DateTime(2026, 1, 2), 1, 30).toUtc(),
      DateTime.utc(2026, 1, 1, 20),
    );
  });
}
