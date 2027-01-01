import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ExportState extends AppState {
  _ExportState({required this.apiKeyMode});

  final bool apiKeyMode;
  final calls = <String>[];

  @override
  bool get isApiKeyMode => apiKeyMode;

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    calls.add('GET $path');
    return <String, dynamic>{};
  }
}

Future<_ExportState> _open(
  WidgetTester tester, {
  required bool apiKeyMode,
}) async {
  SharedPreferences.setMockInitialValues({});
  final state = _ExportState(apiKeyMode: apiKeyMode)
    ..server = 'https://scrob.example'
    ..apiKey = apiKeyMode ? 'key' : null
    ..token = apiKeyMode ? null : 'session';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const SettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

ListTile _exportTile(WidgetTester tester) => tester.widget<ListTile>(
  find
      .ancestor(
        of: find.text('Export my data'),
        matching: find.byType(ListTile),
      )
      .first,
);

void main() {
  testWidgets('an API-key session has no export tile and one explanation', (
    tester,
  ) async {
    final state = await _open(tester, apiKeyMode: true);
    // The Account section (and its export tile) is hidden for API-key
    // sessions; the explanation lives once, in the API-key card.
    expect(find.text('Export my data'), findsNothing);
    expect(
      find.textContaining('data export need a password login'),
      findsOneWidget,
    );
    expect(find.text('Sign in with a password to export'), findsNothing);
    expect(state.calls.where((call) => call.contains('/export')), isEmpty);
    expect(find.textContaining('Could not export'), findsNothing);
    expect(state.isLoggedIn, isTrue);
    expect(state.apiKey, 'key');
  });

  testWidgets('a password session has exactly one export tile, enabled', (
    tester,
  ) async {
    await _open(tester, apiKeyMode: false);
    await tester.scrollUntilVisible(
      find.text('Export my data'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Export my data'), findsOneWidget);
    expect(find.text('Sign in with a password to export'), findsNothing);
    expect(
      find.text('ZIP of history, ratings, collection, lists and comments'),
      findsOneWidget,
    );
    final tile = _exportTile(tester);
    expect(tile.enabled, isTrue);
    expect(tile.onTap, isNotNull);
  });

  test('a 401 on the export route in API-key mode keeps the API key', () async {
    SharedPreferences.setMockInitialValues({});
    final seen = <String>[];
    final httpClient = MockClient((request) async {
      seen.add(request.url.path);
      return http.Response('{"detail":"Unauthorized"}', 401);
    });
    final state = AppState(httpClient: httpClient)
      ..server = 'https://scrob.example'
      ..apiKey = 'key';
    addTearDown(state.dispose);
    await expectLater(
      state.getBytes('/export/data'),
      throwsA(isA<ApiException>()),
    );
    expect(state.apiKey, 'key');
    expect(state.token, isNull);
    expect(state.isLoggedIn, isTrue);
    // Only the export request; no confirmation probe, no credential wipe.
    expect(seen, ['/api/proxy/export/data']);
  });

  test(
    'a 401 on export in password mode is confirmed before sign-out',
    () async {
      SharedPreferences.setMockInitialValues({});
      final seen = <String>[];
      final httpClient = MockClient((request) async {
        seen.add('${request.method} ${request.url.path}');
        // The renewal endpoint declines the typed session.
        if (request.url.path.endsWith('/auth/session/renew')) {
          return http.Response('{"detail":"too new"}', 429);
        }
        if (request.url.path.endsWith('/export/data')) {
          return http.Response('{"detail":"Forbidden"}', 401);
        }
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response('{"id": 1, "username": "me"}', 200);
        }
        return http.Response('{}', 401);
      });
      final state = AppState(httpClient: httpClient)
        ..server = 'https://scrob.example'
        ..token = 'session';
      addTearDown(state.dispose);
      await expectLater(
        state.getBytes('/export/data'),
        throwsA(isA<ApiException>()),
      );
      expect(seen, contains('GET /api/proxy/export/data'));
      expect(seen, contains('GET /api/proxy/auth/me'));
      expect(state.token, 'session');
      expect(state.isLoggedIn, isTrue);
    },
  );
}
