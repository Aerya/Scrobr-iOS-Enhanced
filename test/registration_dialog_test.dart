import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/login_screen.dart';

/// State that answers the registration-status check used to show the button.
class _RegisterState extends AppState {
  _RegisterState({this.setupRequired = false});
  final bool setupRequired;

  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => {'enabled': true, 'setup_token_required': setupRequired};
}

Future<http.Response> _ok(http.Request request) async =>
    http.Response('{}', 200);

/// Installs [handler] for the request the registration dialog sends through
/// its own ApiClient (http's default client), then opens the dialog.
Future<void> _openRegister(
  WidgetTester tester,
  Future<http.Response> Function(http.Request request) handler,
  Future<void> Function() body, {
  bool setupRequired = false,
}) async {
  final state = _RegisterState(setupRequired: setupRequired)
    ..server = 'https://scrob.example';
  addTearDown(state.dispose);
  // A tall surface keeps every registration field onstage, so taps and
  // typing reach the inputs directly.
  tester.view.physicalSize = const Size(1200, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const LoginScreen()),
    ),
  );
  await tester.pumpAndSettle();
  final create = find.text('Create an account');
  await tester.ensureVisible(create);
  await tester.tap(create);
  await tester.pumpAndSettle();
  await http.runWithClient(body, () => MockClient(handler));
}

/// The dialog's inputs in display order: Email, Setup token (only when the
/// server asks for one), Username, Password. Scoped to the dialog so the
/// login screen's own fields behind it are never matched.
Finder _dialogFields() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);
Finder _email() => _dialogFields().at(0);
Finder _username({bool withToken = false}) =>
    _dialogFields().at(withToken ? 2 : 1);
Finder _password({bool withToken = false}) =>
    _dialogFields().at(withToken ? 3 : 2);

FilledButton _createButton(WidgetTester tester) => tester.widget<FilledButton>(
  find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(FilledButton),
  ),
);

Future<void> _fill(WidgetTester tester) async {
  // Type in field order so each keystroke lands on the field already focused.
  await tester.enterText(_email(), 'a@example.test');
  await tester.enterText(_password(), 'secret');
  await tester.pump();
  await tester.enterText(_username(), 'alice');
  await tester.pump();
}

void main() {
  testWidgets('Create is disabled until every field has text', (tester) async {
    await _openRegister(tester, _ok, () async {
      expect(_createButton(tester).onPressed, isNull);
      await tester.enterText(_email(), 'a@example.test');
      await tester.pump();
      expect(_createButton(tester).onPressed, isNull);
      await tester.enterText(_password(), 'secret');
      await tester.pump();
      expect(_createButton(tester).onPressed, isNull);
      await tester.enterText(_username(), 'alice');
      await tester.pump();
      expect(_createButton(tester).onPressed, isNotNull);
    });
  });

  testWidgets('the setup token field is required when requested', (
    tester,
  ) async {
    await _openRegister(tester, _ok, () async {
      await tester.enterText(_email(), 'a@example.test');
      await tester.enterText(_username(withToken: true), 'alice');
      await tester.enterText(_password(withToken: true), 'secret');
      await tester.pump();
      expect(_createButton(tester).onPressed, isNull);
      await tester.enterText(_dialogFields().at(1), 'first-token');
      await tester.pump();
      expect(_createButton(tester).onPressed, isNotNull);
    }, setupRequired: true);
  });

  testWidgets('a failed registration keeps the dialog and everything typed', (
    tester,
  ) async {
    final bodies = <Map<String, dynamic>>[];
    await _openRegister(
      tester,
      (request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response('{"detail":"Email already registered"}', 400);
      },
      () async {
        await _fill(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(FilledButton),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Create account'), findsOneWidget);
        expect(find.text('Email already registered'), findsOneWidget);
        expect(find.text('a@example.test'), findsOneWidget);
        expect(find.text('alice'), findsOneWidget);
        expect(find.text('secret'), findsOneWidget);
        expect(bodies, hasLength(1));
        expect(bodies.single['username'], 'alice');
        expect(bodies.single.containsKey('setup_token'), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });

  testWidgets('tapping Create while a request runs sends it once', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await _openRegister(
      tester,
      (request) async {
        calls++;
        await pending.future;
        return http.Response('{"status":"ok"}', 200);
      },
      () async {
        await _fill(tester);
        final submit = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(FilledButton),
        );
        await tester.tap(submit);
        await tester.pump();
        expect(calls, 1);
        expect(_createButton(tester).onPressed, isNull);
        await tester.tap(submit, warnIfMissed: false);
        await tester.pump();
        expect(calls, 1);
        pending.complete();
        await tester.pumpAndSettle();
        expect(find.text('Create account'), findsNothing);
        expect(
          find.text('Account created. Check your email if validation is on.'),
          findsOneWidget,
        );
      },
    );
  });

  testWidgets('the password eye toggles with localized tooltips', (
    tester,
  ) async {
    await _openRegister(tester, _ok, () async {
      final password = _password();
      expect(tester.widget<TextField>(password).obscureText, isTrue);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byTooltip('Show password'),
        ),
      );
      await tester.pump();
      expect(tester.widget<TextField>(password).obscureText, isFalse);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byTooltip('Hide password'),
        ),
      );
      await tester.pump();
      expect(tester.widget<TextField>(password).obscureText, isTrue);
    });
  });
}
