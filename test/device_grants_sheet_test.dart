import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/screens/settings_screen.dart';

void main() {
  testWidgets('revocation blocks duplicates, reports errors and retries', (
    tester,
  ) async {
    final pending = Completer<void>();
    final ids = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                unawaited(
                  showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => DeviceGrantsSheet(
                      grants: const [
                        {'id': 7, 'client_name': 'TV'},
                      ],
                      revoke: (id) async {
                        ids.add(id);
                        if (ids.length == 1) await pending.future;
                      },
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revoke'));
    await tester.pump();
    await tester.tap(find.text('Revoke'));
    expect(ids, [7]);
    pending.completeError(Exception('Offline'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not revoke access'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    expect(ids, [7, 7]);
    expect(find.byType(DeviceGrantsSheet), findsNothing);
  });
}
