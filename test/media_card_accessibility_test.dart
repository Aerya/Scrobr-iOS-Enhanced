import 'package:flutter/semantics.dart' as semantics;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/widgets/common.dart';

const _item = {'title': 'Orbit', 'type': 'movie'};

Future<void> _mount(WidgetTester tester, MediaCard card) async {
  final state = AppState();
  addTearDown(state.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: ScrobScope(
        notifier: state,
        child: Scaffold(body: card),
      ),
    ),
  );
}

void main() {
  testWidgets('a tap near the watched shortcut edge does not open the poster', (
    tester,
  ) async {
    var watched = 0;
    await _mount(
      tester,
      MediaCard(
        item: _item,
        onTap: () => fail('Unexpected navigation'),
        onWatchToggle: () async {
          watched++;
        },
      ),
    );
    final target = tester.getRect(find.byTooltip('Mark watched'));
    expect(target.size, const Size.square(48));
    await tester.tapAt(target.centerLeft + const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(watched, 1);
  });

  testWidgets('media card exposes navigation, long press and mark watched', (
    tester,
  ) async {
    final calls = <String>[];
    await _mount(
      tester,
      MediaCard(
        item: _item,
        onTap: () => calls.add('open'),
        onLongPress: () => calls.add('hold'),
        onWatchToggle: () async => calls.add('watched'),
      ),
    );
    final node = tester.getSemantics(find.bySemanticsLabel(RegExp('^Orbit')));
    final owner = node.owner!;
    owner.performAction(node.id, semantics.SemanticsAction.tap);
    owner.performAction(node.id, semantics.SemanticsAction.longPress);
    final action = semantics.CustomSemanticsAction(label: 'Mark watched');
    owner.performAction(
      node.id,
      semantics.SemanticsAction.customAction,
      semantics.CustomSemanticsAction.getIdentifier(action),
    );
    expect(calls, ['open', 'hold', 'watched']);
  });

  testWidgets('selected watched card announces state and activates selection', (
    tester,
  ) async {
    var selections = 0;
    await _mount(
      tester,
      MediaCard(
        item: const {..._item, 'watched': true, 'tmdb_rating': 7.5},
        selectable: true,
        selected: true,
        onSelect: () => selections++,
        onTap: () => fail('Unexpected navigation'),
        onWatchToggle: () async => fail('Already watched'),
      ),
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('^Orbit.*Rating.*Watched')),
    );
    expect(
      node,
      containsSemantics(isSelected: true, isButton: true, hasTapAction: true),
    );
    node.owner!.performAction(node.id, semantics.SemanticsAction.tap);
    expect(selections, 1);
  });
}
