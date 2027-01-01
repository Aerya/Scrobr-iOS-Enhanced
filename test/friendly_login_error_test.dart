import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/api.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/friendly_error.dart';
import 'package:scrobr/screens/login_screen.dart';

/// State whose login fails the way the server reports a wrong password or an
/// invalid 2FA code.
class _LoginState extends AppState {
  _LoginState(this.error);

  final Object error;

  @override
  Future<Map<String, dynamic>> login(
    String username,
    String password, {
    bool remember = false,
  }) async => throw error;
}

Future<void> _signIn(
  WidgetTester tester,
  Object error,
  Future<void> Function(_LoginState state) check,
) async {
  final state = _LoginState(error)..server = 'https://scrob.example';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const LoginScreen()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).at(0), 'alice');
  await tester.enterText(find.byType(TextField).at(1), 'wrong');
  final signIn = find.widgetWithText(FilledButton, 'Sign in');
  await tester.ensureVisible(signIn);
  await tester.tap(signIn);
  await tester.pumpAndSettle();
  await check(state);
}

Future<void> _openServerSetup(WidgetTester tester) async {
  final state = _LoginState(const SocketException('unused'))..server = '';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const LoginScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _connect(WidgetTester tester, String url) async {
  await tester.enterText(find.byType(TextField).first, url);
  final connect = find.widgetWithText(FilledButton, 'Connect');
  await tester.ensureVisible(connect);
  await tester.tap(connect);
  await tester.pumpAndSettle();
}

void main() {
  test('a wrong password keeps its server message instead of expired', () {
    expect(
      friendlyError(ApiException(401, 'Incorrect username or password')),
      'Incorrect username or password',
    );
    expect(
      friendlyError(ApiException(401, 'Invalid verification code')),
      'Invalid verification code',
    );
    expect(
      friendlyError(ApiException(401, 'Invalid or expired token')),
      'Your session has expired. Please sign in again.',
    );
  });

  test('an HTML error page and socket errors become short sentences', () {
    expect(
      friendlyError(
        ApiException(502, '<html><body><h1>502 Bad Gateway</h1></body>'),
      ),
      'The server had a problem (error 502). Try again in a moment.',
    );
    expect(
      friendlyError(const SocketException('Failed host lookup')),
      contains("Can't reach your server"),
    );
  });

  test('app-written connection failures are shown verbatim', () {
    const hint =
        'HTTP is not encrypted. Use HTTPS for a public server; plain HTTP is '
        'only accepted for localhost, .local and private LAN addresses.';
    const messages = [
      'Enter your server URL',
      hint,
      'That URL is not a Scrob server.',
      'Server did not return a 2FA challenge token',
    ];
    for (final message in messages) {
      expect(friendlyError(ApiException(0, message)), message, reason: message);
    }
    final long = 'Could not connect to ${'x' * 200}';
    expect(friendlyError(ApiException(0, long)), long);
  });

  test('status zero transport failures keep their friendly text', () {
    const timeout =
        'The server took too long to respond. '
        'Check your connection and try again.';
    const unreachable =
        "Can't reach your server. Check your connection and try again.";
    expect(
      friendlyError(ApiException(0, 'Request timed out', '/auth/login')),
      timeout,
    );
    expect(
      friendlyError(
        ApiException(
          0,
          'Could not connect to https://scrob.example: '
          'Network error: ClientException: Failed host lookup',
        ),
      ),
      unreachable,
    );
  });

  testWidgets('login shows a wrong password, not session expired', (
    tester,
  ) async {
    await _signIn(
      tester,
      ApiException(401, 'Incorrect username or password', '/auth/login'),
      (state) async {
        expect(find.text('Incorrect username or password'), findsOneWidget);
        expect(find.textContaining('session has expired'), findsNothing);
      },
    );
  });

  testWidgets('login shows an invalid verification code verbatim', (
    tester,
  ) async {
    await _signIn(
      tester,
      ApiException(401, 'Invalid verification code', '/auth/2fa/verify-login'),
      (state) async {
        expect(find.text('Invalid verification code'), findsOneWidget);
      },
    );
  });

  testWidgets('login never shows a raw HTML page', (tester) async {
    await _signIn(
      tester,
      ApiException(502, '<html><body><h1>502 Bad Gateway</h1></body>'),
      (state) async {
        expect(find.textContaining('<html>'), findsNothing);
        expect(find.textContaining('error 502'), findsOneWidget);
      },
    );
  });

  testWidgets('server setup keeps the HTTPS hint for a public http host', (
    tester,
  ) async {
    await _openServerSetup(tester);
    await _connect(tester, 'http://scrob.example');
    // The inline amber hint repeats the URL warning; the error banner now
    // shows the same sentence instead of a connection failure.
    expect(find.textContaining('HTTP is not encrypted'), findsNWidgets(2));
    expect(find.textContaining("Can't reach your server"), findsNothing);
  });

  testWidgets('server setup says a URL is not a Scrob server', (tester) async {
    await http.runWithClient(() async {
      await _openServerSetup(tester);
      await _connect(tester, 'https://not-scrob.example');
      expect(find.text('That URL is not a Scrob server.'), findsOneWidget);
      expect(find.textContaining("Can't reach your server"), findsNothing);
    }, () => MockClient((request) async => http.Response('{}', 200)));
  });
}
