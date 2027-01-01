import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/connections_screen.dart';

class _ConnectionsState extends AppState {
  final puts = <Object?>[];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/auth/connections') {
      return [
        {
          'id': 5,
          'type': 'jellyfin',
          'name': 'Home',
          'url': 'https://jf.example',
        },
      ];
    }
    if (path == '/sync/connection/5/libraries') {
      return {
        'libraries': [
          {
            'id': 'lib-a',
            'name': 'Movies',
            'type': 'movies',
            'selected': false,
          },
          {
            'id': 'lib-b',
            'name': 'Shows',
            'type': 'tvshows',
            'selected': false,
          },
        ],
        'all_selected': true,
      };
    }
    return {};
  }

  @override
  Future<dynamic> put(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    puts.add(body);
    return {};
  }
}

class _SelectedLibraryState extends _ConnectionsState {
  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/sync/connection/5/libraries') {
      return {
        'libraries': [
          {'id': 'lib-a', 'name': 'Movies', 'type': 'movies', 'selected': true},
        ],
        'all_selected': false,
      };
    }
    return super.get(path, query, cacheTtl);
  }
}

void main() {
  test(
    'only supported connections advertising the flag can change unmatched sync',
    () {
      for (final type in ['plex', 'jellyfin', 'emby']) {
        expect(canIgnoreUnmatched({'type': type}), isFalse);
        for (final flag in [false, true]) {
          expect(
            canIgnoreUnmatched({'type': type, 'ignore_unmatched': flag}),
            isTrue,
          );
        }
      }
      expect(
        canIgnoreUnmatched({'type': 'plex', 'ignore_unmatched': null}),
        isFalse,
      );
      expect(
        canIgnoreUnmatched({'type': 'stremio', 'ignore_unmatched': true}),
        isFalse,
      );
    },
  );

  test('saving a library selection sends the field the server reads', () {
    expect(librarySelectionBody({'type': 'plex'}, {'1', '4'}), {
      'library_keys': ['1', '4'],
    });
    for (final type in ['jellyfin', 'emby', 'silo']) {
      final body = librarySelectionBody({'type': type}, {'lib-a', 'lib-b'});
      expect(body, {
        'library_ids': ['lib-a', 'lib-b'],
      }, reason: type);
      expect(body.containsKey('library_keys'), isFalse, reason: type);
    }
    expect(librarySelectionBody({'type': 'jellyfin'}, {}), {
      'library_ids': <String>[],
    });
  });

  test('libraries are offered only for servers that return them', () {
    for (final type in ['plex', 'jellyfin', 'emby', 'silo']) {
      expect(hasLibraryPicker({'type': type}), isTrue, reason: type);
    }
    for (final type in ['nuvio', 'stremio', 'arvio']) {
      expect(hasLibraryPicker({'type': type}), isFalse, reason: type);
    }
  });

  testWidgets('unticking the last library warns that all libraries sync', (
    tester,
  ) async {
    final state = _SelectedLibraryState()..server = 'https://scrob.example';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const ConnectionsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose libraries'));
    await tester.pumpAndSettle();
    const note = 'No libraries selected: all libraries are synced';
    expect(find.text(note), findsNothing);
    await tester.tap(find.text('Movies'));
    await tester.pumpAndSettle();
    expect(find.text(note), findsOneWidget);
  });

  testWidgets('picker says when all libraries are synced and saves ids', (
    tester,
  ) async {
    final state = _ConnectionsState()..server = 'https://scrob.example';
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const ConnectionsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose libraries'));
    await tester.pumpAndSettle();
    expect(
      find.text('No libraries selected: all libraries are synced'),
      findsOneWidget,
    );
    await tester.tap(find.text('Movies'));
    await tester.pumpAndSettle();
    expect(
      find.text('No libraries selected: all libraries are synced'),
      findsNothing,
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.puts, [
      {
        'library_ids': ['lib-a'],
      },
    ]);
  });
}
