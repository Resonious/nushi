import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/disclosure.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/collapsible.dart';
import 'package:nushi/transcript/transcript.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// Vim mode's fold keys through real key events (ADR 0157's amendment of
// 2026-12-05): zo, zc, za and Enter on a thought and a tool call, the
// same state a click sets and keeps, the cursor on the header and into
// what opened, the view staying.

const _thought =
    'The frost dates decide it. Peas take the cold, so they go in first.';

final List<Item> _items = [
  userSays('u', 'Which seeds go in first?'),
  Item(id: 'think', kind: ItemKind.ITEM_KIND_THOUGHT, text: _thought),
  Item(
    id: 'read',
    kind: ItemKind.ITEM_KIND_TOOL_CALL,
    toolKind: 'read',
    title: 'Read seeds.md',
    status: 'completed',
    text: 'Peas, then spinach, then kale.',
  ),
  agentSays('a', 'Peas go in first, then spinach.'),
];

/// The app on [items] with the mode entered on the answer's first
/// character: a click on it, then Esc.
Future<(Daemon, TranscriptVim)> _normal(
  WidgetTester tester, {
  List<Item>? items,
}) async {
  final (d, _) = await vimApp(tester, items: items ?? _items);
  await tester.tap(
    find.textContaining('Peas go in first', findRichText: true),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await vimEsc(tester);
  final vim = vimOf(d);
  expect(vim.mode, VimMode.normal);
  return (d, vim);
}

/// The text under the cursor, on to its entry's end.
String _at(WidgetTester tester, TranscriptVim vim) =>
    vimFrom(tester, vim.cursor!);

/// Whether the chevrons in the transcript say open, in order.
List<bool> _open(WidgetTester tester) => [
  for (final c in tester.widgetList<TurnChevron>(
    find.descendant(
      of: find.byType(Transcript),
      matching: find.byType(TurnChevron),
    ),
  ))
    c.open,
];

/// [text]'s box on screen.
Rect _box(WidgetTester tester, String text) =>
    tester.getRect(find.textContaining(text, findRichText: true).last);

Future<void> _enter(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('zo opens the thought the cursor is on, as a click would and '
      'kept as one is; the cursor stays on its header and the header where '
      'it was; j and w then walk into its words', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'kk');
    expect(_at(tester, vim), startsWith('Thought'));
    expect(_open(tester), [false, false]);
    final header = _box(tester, 'Thought');

    await vimType(tester, 'zo');
    expect(_open(tester), [true, false]);
    expect(chatFolds.value, {
      'c': ['think'],
    });
    expect(_at(tester, vim), startsWith('Thought'));
    expect(vim.hint, isNull);
    // While the words still grow into view, the next key walks them.
    await vimType(tester, 'j');
    expect(_at(tester, vim), _thought);
    await tester.pumpAndSettle();
    expect(_box(tester, 'Thought'), header, reason: 'the view stays');
    await vimType(tester, 'kw');
    expect(_at(tester, vim), _thought);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('zc from inside the open thought closes it, the cursor on '
      'its header; a j at once steps past the words folding away', (
    tester,
  ) async {
    chatFolds.value = {
      'c': ['think'],
    };
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'kk');
    expect(_at(tester, vim), startsWith('The frost'));
    await vimType(tester, 'www');
    final header = _box(tester, 'Thought');

    await vimType(tester, 'zc');
    expect(_open(tester), [false, false]);
    expect(chatFolds.value, isEmpty);
    expect(_at(tester, vim), startsWith('Thought'));
    // The words still shrink away; the cursor's text no longer has them.
    expect(vimText(tester, 'think'), 'Thought');
    await vimType(tester, 'j');
    expect(_at(tester, vim), startsWith('Read seeds.md'));
    await tester.pumpAndSettle();
    expect(_box(tester, 'Thought'), header, reason: 'the view stays');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('za and Enter open and close the fold at the cursor; on a '
      "tool call's row too", (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'k');
    expect(_at(tester, vim), startsWith('Read seeds.md'));

    await vimType(tester, 'za');
    expect(_open(tester), [false, true]);
    expect(chatFolds.value, {
      'c': ['read'],
    });
    await tester.pumpAndSettle();
    await vimType(tester, 'j');
    expect(_at(tester, vim), contains('spinach, then kale.'));
    await _enter(tester);
    expect(_open(tester), [false, false]);
    expect(_at(tester, vim), startsWith('Read seeds.md'));
    await _enter(tester);
    expect(_open(tester), [false, true]);
    await vimType(tester, 'za');
    expect(_open(tester), [false, false]);
    expect(vim.hint, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a fold key with no fold at or around the cursor flashes the '
      'pill; zo on an open fold does nothing, as Vim, without it; a count '
      'is ignored', (tester) async {
    final (d, vim) = await _normal(tester);
    for (final keys in ['zo', 'zc', 'za']) {
      await vimType(tester, keys);
      expect(vim.hint, VimHint.nothing, reason: keys);
      await tester.pump(const Duration(seconds: 2));
      expect(vim.hint, isNull);
    }
    await _enter(tester);
    expect(vim.hint, VimHint.nothing);
    await tester.pump(const Duration(seconds: 2));
    expect(_open(tester), [false, false]);

    await vimType(tester, 'k3zo');
    expect(_open(tester), [false, true]);
    await vimType(tester, 'zo');
    expect(_open(tester), [false, true]);
    expect(vim.hint, isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('one state with the click: a click opens, zc closes; zo '
      'opens, a click closes', (tester) async {
    final (d, vim) = await _normal(tester);
    await tester.tap(find.text('Thought'));
    await tester.pumpAndSettle();
    expect(_open(tester), [true, false]);
    expect(chatFolds.value, {
      'c': ['think'],
    });
    // The click put the cursor on the header.
    await vimType(tester, 'zc');
    expect(_open(tester), [false, false]);
    expect(chatFolds.value, isEmpty);

    await vimType(tester, 'jzo');
    expect(_at(tester, vim), startsWith('Read seeds.md'));
    expect(_open(tester), [false, true]);
    await tester.tap(find.textContaining('seeds.md', findRichText: true).first);
    await tester.pumpAndSettle();
    expect(_open(tester), [false, false]);
    expect(chatFolds.value, isEmpty);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('what zo opened is still open after a relaunch, as what a '
      'click opened is', (tester) async {
    var (d, vim) = await _normal(tester);
    await vimType(tester, 'kzokzo');
    expect(_open(tester), [true, true]);
    await closeView(tester, d);

    forgetRunState();
    expect(Collapsible.opened, isEmpty);
    chatFolds.readFrom(readSaved());
    (d, vim) = await _normal(tester);
    expect(_open(tester), [true, true]);
    expect(vim.mode, VimMode.normal);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('Toggle fold moved to zx: zx opens and closes, za means '
      'nothing, Enter still toggles', (tester) async {
    vimBindings.value = {
      'foldToggle': ['z', 'x'],
    };
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'kzx');
    expect(_open(tester), [false, true]);
    await vimType(tester, 'za');
    expect(vim.hint, VimHint.nothing);
    expect(_open(tester), [false, true]);
    await _enter(tester);
    expect(_open(tester), [false, false]);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in Visual the fold keys and Enter mean nothing: the pill '
      'flashes and the fold stays', (tester) async {
    final (d, vim) = await _normal(tester);
    await vimType(tester, 'kv');
    expect(vim.mode, VimMode.visual);
    for (final keys in ['zo', 'za']) {
      await vimType(tester, keys);
      expect(vim.hint, VimHint.nothing, reason: keys);
    }
    await _enter(tester);
    expect(vim.mode, VimMode.visual);
    expect(_open(tester), [false, false]);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('with Vim mode off Enter and z keys in the transcript open '
      'nothing', (tester) async {
    final (d, _) = await vimApp(tester, items: _items, on: false);
    await tester.tap(
      find.textContaining('Peas go in first', findRichText: true),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    await vimType(tester, 'kzo');
    await _enter(tester);
    await tester.pumpAndSettle();
    expect(_open(tester), [false, false]);
    expect(chatFolds.value, isEmpty);
    await closeView(tester, d);
  }, variant: onMac);
}
