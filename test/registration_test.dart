import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/login_screen.dart';

class _RegistrationState extends AppState {
  _RegistrationState(this.flag);
  final bool? flag;
  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async => {'enabled': true, if (flag != null) 'setup_token_required': flag};
}

void main() {
  for (final flag in <bool?>[null, false, true]) {
    testWidgets('registration respects setup_token_required = $flag', (
      tester,
    ) async {
      final state = _RegistrationState(flag)..server = 'https://example.test';
      addTearDown(state.dispose);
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
      expect(
        find.text('Setup token'),
        flag == true ? findsOneWidget : findsNothing,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
  }
}
