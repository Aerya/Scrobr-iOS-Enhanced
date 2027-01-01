import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/theme.dart';
import 'package:scrobr/screens/connections_screen.dart';

class _ConnectionsState extends AppState {
  final puts = <Object?>[];
  final patches = <Object?>[];
  final deletes = <String>[];
  List<Map<String, dynamic>> connections = [
    {'id': 5, 'type': 'jellyfin', 'name': 'Home', 'url': 'https://jf.example'},
  ];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/auth/connections') {
      return connections;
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

  @override
  Future<dynamic> patch(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    patches.add([path, body]);
    return {};
  }

  @override
  Future<dynamic> delete(String path, [Map<String, dynamic>? query]) async {
    deletes.add(path);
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
      for (final type in ['plex', 'jellyfin', 'emby', 'silo']) {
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

  test('connection types have readable display labels', () {
    expect(connectionTypeLabel({'type': 'silo'}), 'Silo');
    expect(connectionTypeLabel({'type': 'plex'}), 'Plex');
    expect(connectionTypeLabel({'type': 'jellyfin'}), 'Jellyfin');
    expect(connectionTypeLabel({'type': 'emby'}), 'Emby');
    expect(connectionTypeLabel({'type': 'nuvio'}), 'Nuvio');
    expect(connectionTypeLabel({'type': 'stremio'}), 'Stremio');
    expect(connectionTypeLabel({'type': 'arvio'}), 'Arvio');
    expect(connectionTypeLabel({'type': 'future'}), 'Future');
  });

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

  testWidgets('connections show readable labels and Silo can skip unmatched', (
    tester,
  ) async {
    final state = _ConnectionsState()
      ..server = 'https://scrob.example'
      ..connections = [
        {
          'id': 6,
          'type': 'silo',
          'name': 'Home Silo',
          'url': 'https://silo.example',
          'ignore_unmatched': false,
        },
      ];
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const ConnectionsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Silo · '), findsOneWidget);
    expect(find.textContaining('silo · '), findsNothing);
    final toggle = find.text('Skip unmatched titles');
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(state.patches, [
      [
        '/auth/connections/6',
        {'ignore_unmatched': true},
      ],
    ]);
  });

  testWidgets('empty connections name Silo and keep linking web-only', (
    tester,
  ) async {
    final state = _ConnectionsState()
      ..server = 'https://scrob.example'
      ..connections = [];
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const ConnectionsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Silo on the Scrob web UI'), findsOneWidget);
    expect(find.text('Open web connections'), findsOneWidget);
  });

  testWidgets('delete dialog names the connection and acts only on confirm', (
    tester,
  ) async {
    final state = _ConnectionsState()
      ..server = 'https://scrob.example'
      ..connections = [
        {
          'id': 9,
          'type': 'plex',
          'name': 'Living room',
          'url': 'https://plex.example',
        },
      ];
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ScrobScope(notifier: state, child: const ConnectionsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Remove the Plex connection "Living room"? '
        'Your watch history stays.',
      ),
      findsOneWidget,
    );
    // Only the dialog names the connection now; the list row does not.
    expect(find.text('Living room'), findsOneWidget);
    final label = tester.widget<Text>(
      find.descendant(
        of: find.widgetWithText(TextButton, 'Delete'),
        matching: find.text('Delete'),
      ),
    );
    expect(label.style?.color, kDanger);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(state.deletes, isEmpty);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(state.deletes, ['/auth/connections/9']);
  });
}
