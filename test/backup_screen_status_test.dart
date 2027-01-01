import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/backup_schedule.dart';
import 'package:scrobr/screens/backup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _open(WidgetTester tester) async {
  final state = AppState();
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(notifier: state, child: const BackupScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

/// Simulates the native backup worker: another process replaced the
/// preferences file, so the cached instance is stale until reload().
Future<void> _workerWrites(Map<String, Object> values) async {
  final prefs = await SharedPreferences.getInstance();
  final current = <String, Object>{
    for (final key in prefs.getKeys())
      if (prefs.get(key) case final value?) key: value,
  };
  SharedPreferences.setMockInitialValues({...current, ...values});
}

/// Leaves the app like Android does: inactive, hidden, paused; then back
/// through hidden and inactive to resumed (AppLifecycleListener asserts the
/// order of the intermediate states).
void _pause(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
}

void _resume(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  testWidgets('a backup written by the worker shows after the app resumes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await _open(tester);
    expect(find.textContaining('Last backup:'), findsNothing);

    await tester.runAsync(() async {
      await _workerWrites({
        backupLastKey: 'scrobr-backup-test-20270101-0300.bak',
        backupLastErrorKey: 'old error',
      });
    });
    // The worker replaced the file behind the cached instance. Without a
    // reload on resume the screen keeps showing the status from open time.
    _pause(tester);
    await tester.pump();
    expect(find.textContaining('old error'), findsNothing);
    _resume(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Last backup: scrobr-backup-test-20270101-0300.bak'),
      findsOneWidget,
    );
  });

  testWidgets('a failed backup written by the worker shows after resume', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      backupLastKey: 'scrobr-backup-test-20270101-0100.bak',
    });
    await _open(tester);
    expect(
      find.text('Last backup: scrobr-backup-test-20270101-0100.bak'),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      await _workerWrites({
        backupLastKey: 'scrobr-backup-test-20270101-0100.bak',
        backupLastErrorKey: 'Backup request failed (HTTP 503)',
      });
    });
    _pause(tester);
    await tester.pump();
    _resume(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Last error: Backup request failed (HTTP 503)'),
      findsOneWidget,
    );
  });

  testWidgets('opening the screen reads the status the worker wrote', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    // Warm the cached instance the way a running app has, before the worker
    // replaces the file.
    final cached = await SharedPreferences.getInstance();
    expect(cached.getString(backupLastKey), isNull);
    SharedPreferences.setMockInitialValues({
      backupLastKey: 'scrobr-backup-test-20270101-0300.bak',
    });
    await _open(tester);
    expect(
      find.text('Last backup: scrobr-backup-test-20270101-0300.bak'),
      findsOneWidget,
    );
  });
}
