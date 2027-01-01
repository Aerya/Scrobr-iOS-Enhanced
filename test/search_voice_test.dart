import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/search_screen.dart';

class _Voice implements VoiceInput {
  _Voice({this.available = true});
  final bool available;
  int initializes = 0;
  int listens = 0;
  void Function(String words)? onResult;
  void Function(String error)? onError;

  @override
  Future<bool> initialize({void Function(String error)? onError}) async {
    initializes++;
    this.onError = onError;
    return available;
  }

  @override
  Future<void> listen({required void Function(String words) onResult}) async {
    listens++;
    this.onResult = onResult;
  }

  @override
  Future<void> stop() async {}
}

class _SearchState extends AppState {
  final queries = <Map<String, dynamic>?>[];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/media/search') queries.add(query);
    return <String, dynamic>{'results': <dynamic>[], 'total_pages': 1};
  }
}

Future<_SearchState> _open(WidgetTester tester, VoiceInput voice) async {
  final state = _SearchState()..server = 'https://scrob.example';
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: state,
        child: SearchScreen(voiceInput: voice),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

void main() {
  test('silence error codes are not voice failures', () {
    expect(isSilenceError('error_no_match'), isTrue);
    expect(isSilenceError('error_speech_timeout'), isTrue);
    expect(isSilenceError('ERROR_NO_MATCH'), isTrue);
    expect(isSilenceError('error_network'), isFalse);
    expect(isSilenceError('error_permission'), isFalse);
    expect(isSilenceError(''), isFalse);
  });

  testWidgets('opening Search shows the mic without asking for it', (
    tester,
  ) async {
    final voice = _Voice();
    await _open(tester, voice);
    expect(find.byTooltip('Search by voice'), findsOneWidget);
    expect(voice.initializes, 0);
    expect(voice.listens, 0);
  });

  testWidgets('the first mic tap initialises and listens once, then types', (
    tester,
  ) async {
    final voice = _Voice();
    final state = await _open(tester, voice);
    await tester.tap(find.byTooltip('Search by voice'));
    await tester.pumpAndSettle();
    expect(voice.initializes, 1);
    expect(voice.listens, 1);
    voice.onResult!('matrix');
    await tester.pumpAndSettle();
    expect(state.queries.last?['q'], 'matrix');
    await tester.tap(find.byTooltip('Search by voice'));
    await tester.pumpAndSettle();
    expect(voice.initializes, 1);
    expect(voice.listens, 2);
  });

  testWidgets('a denied microphone explains and keeps typing usable', (
    tester,
  ) async {
    final voice = _Voice(available: false);
    final state = await _open(tester, voice);
    await tester.tap(find.byTooltip('Search by voice'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Voice search is unavailable. Check microphone access or keep typing.',
      ),
      findsOneWidget,
    );
    expect(voice.listens, 0);
    await tester.enterText(find.byType(TextField).first, 'dune');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(state.queries.last?['q'], 'dune');
  });

  testWidgets('a throwing recognizer does not break the screen', (
    tester,
  ) async {
    final voice = _ThrowingVoice();
    await _open(tester, voice);
    await tester.tap(find.byTooltip('Search by voice'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Voice search is unavailable. Check microphone access or keep typing.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('silence does not show the unavailable note', (tester) async {
    final voice = _Voice();
    await _open(tester, voice);
    await tester.tap(find.byTooltip('Search by voice'));
    await tester.pumpAndSettle();
    const note =
        'Voice search is unavailable. Check microphone access or keep typing.';
    voice.onError!('error_no_match');
    await tester.pump();
    expect(find.text(note), findsNothing);
    voice.onError!('error_speech_timeout');
    await tester.pump();
    expect(find.text(note), findsNothing);
    voice.onError!('error_network');
    await tester.pump();
    expect(find.text(note), findsOneWidget);
  });
}

class _ThrowingVoice implements VoiceInput {
  @override
  Future<bool> initialize({void Function(String error)? onError}) async =>
      throw StateError('missing plugin');

  @override
  Future<void> listen({required void Function(String words) onResult}) async {}

  @override
  Future<void> stop() async {}
}
