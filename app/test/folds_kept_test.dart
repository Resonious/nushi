import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/disclosure.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/collapsible.dart';
import 'package:nushi/transcript/folds.dart';
import 'package:nushi/transcript/transcript.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// Tool calls and thoughts opened by hand come back open after a relaunch
// (ADR 0027's amendment of 2026-12-02), in their own chat only.

final List<Item> _items = [
  userSays('u', 'Which seeds go in first?'),
  Item(
    id: 'think',
    kind: ItemKind.ITEM_KIND_THOUGHT,
    text: 'The frost dates decide it.',
  ),
  Item(
    id: 'read',
    kind: ItemKind.ITEM_KIND_TOOL_CALL,
    toolKind: 'read',
    title: 'Read seeds.md',
    status: 'completed',
    text: 'Peas, then spinach, then kale.',
  ),
  agentSays('a', 'Peas go in first.'),
];

Future<Daemon> _launch(WidgetTester tester, String id) async {
  viewport(tester, const Size(1400, 900));
  final fake =
      FakeDaemon([
          chat('rose', 'claude', 'Plan the beds'),
          chat('fern', 'claude', 'Plan the pots'),
        ])
        ..chatItems['rose'] = _items
        ..chatItems['fern'] = _items;
  final d = await fake.connect(tester);
  d.select(id);
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

/// The call's row, to click.
final Finder _call = find.textContaining('seeds.md', findRichText: true);

/// Whether the chevrons say open: the thought's, then the call's.
List<bool> _open(WidgetTester tester) => [
  for (final c in tester.widgetList<TurnChevron>(
    find.descendant(
      of: find.byType(Transcript),
      matching: find.byType(TurnChevron),
    ),
  ))
    c.open,
];

void main() {
  testWidgets('a thought and a call opened by hand stay open after a '
      'relaunch, in their chat only', (tester) async {
    var d = await _launch(tester, 'rose');
    expect(_open(tester), [false, false]);
    await tester.tap(find.text('Thought'));
    await tester.tap(_call);
    await tester.pumpAndSettle();
    expect(_open(tester), [true, true]);
    expect(chatFolds.value, {
      'rose': ['think', 'read'],
    });
    await closeView(tester, d);

    // The next launch: nothing of this run's memory, app.json read anew.
    forgetRunState();
    expect(Collapsible.opened, isEmpty);
    chatFolds.readFrom(readSaved());
    d = await _launch(tester, 'rose');
    expect(_open(tester), [true, true]);
    await closeView(tester, d);

    // Another chat with the same ids keeps its own.
    d = await _launch(tester, 'fern');
    expect(_open(tester), [false, false]);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('one closed again is no longer kept', (tester) async {
    chatFolds.value = {
      'rose': ['think', 'read'],
    };
    final d = await _launch(tester, 'rose');
    await tester.tap(_call);
    await tester.pumpAndSettle();
    expect(chatFolds.value, {
      'rose': ['think'],
    });
    await closeView(tester, d);
  }, variant: onMac);

  test('a chat keeps its last 200, and the chats their last 20', () {
    for (var i = 0; i < 300; i++) {
      keepFold('rose', 'item-$i', open: true);
    }
    expect(chatFolds.value['rose'], hasLength(foldsKept));
    expect(chatFolds.value['rose']!.last, 'item-299');
    for (var c = 0; c < 500; c++) {
      keepFold('chat$c', 'item-1', open: true);
    }
    expect(chatFolds.value, hasLength(foldChats));
    expect(chatFolds.value.keys.last, 'chat499');
  });
}
