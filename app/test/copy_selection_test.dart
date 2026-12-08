import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// A transcript's selection copied in both forms: ⌘C and the menu's Copy
// as shown, ⇧⌘C and the menu's second Copy as Markdown, across
// messages, a reply card's quote and linked files.

/// The app on [items], one chat's, with [files] linked.
Future<Daemon> _app(
  WidgetTester tester,
  List<Item> items, {
  List<String> files = const [],
}) async {
  viewport(tester, const Size(1400, 900));
  showDetails.value = false;
  final c = chat('a', 'claude', 'a');
  final fake = FakeDaemon([c])
    ..answer = (input) => switch (input) {
      GetChatRequest() => GetChatResponse(chat: c, items: items),
      FindChatFilesRequest() => FindChatFilesResponse(found: files),
      _ => null,
    };
  final d = await fake.connect(tester);
  d.select('a');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

/// A drag from [from] to [to], as a mouse makes it.
Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: from);
  await tester.pump();
  await mouse.down(from);
  await tester.pump();
  await mouse.moveTo(Offset.lerp(from, to, .5)!);
  await tester.pump();
  await mouse.moveTo(to);
  await tester.pump();
  await mouse.up();
  await tester.pump();
  await mouse.removePointer();
  await tester.pump();
}

/// Where [word] starts and ends in the paragraph that has it.
(Offset, Offset) _ends(WidgetTester tester, String word) {
  final text = tester.renderObject<RenderParagraph>(
    find.textContaining(word, findRichText: true).last,
  );
  final i = text.text.toPlainText().indexOf(word);
  final box = text
      .getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + word.length),
      )
      .first
      .toRect();
  return (
    text.localToGlobal(box.centerLeft + const Offset(1, 0)),
    text.localToGlobal(box.centerRight - const Offset(1, 0)),
  );
}

/// Selects from [from]'s start to [to]'s end.
Future<void> _select(WidgetTester tester, String from, String to) =>
    _drag(tester, _ends(tester, from).$1, _ends(tester, to).$2);

void main() {
  setUpAll(loadFonts);

  testWidgets('across messages and a reply card: ⌘C as shown, ⇧⌘C as '
      'Markdown, the messages between never parsed', (tester) async {
    final copied = clipboardCopies(tester);
    final d = await _app(tester, [
      agentSays('a', '- Begin **the linter** with `FAST=1` set.'),
      userSays(
        'b',
        withReplies([
          (quote: 'Lint first, please', text: 'Why *this*?', from: ''),
        ], 'And the `rest` of it.'),
      ),
      agentSays('c', 'Because *speed* matters.'),
    ]);
    await _select(tester, 'Begin', 'matters.');
    await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
    expect(
      copied.last,
      allOf(startsWith('Begin the linter'), endsWith('Because speed matters.')),
    );
    copyParses = 0;
    await press(
      tester,
      LogicalKeyboardKey.keyC,
      cmd: true,
      shift: true,
      settle: false,
    );
    expect(
      copied.last,
      '- Begin **the linter** with `FAST=1` set.\n\n'
      '> Lint first, please\n\n'
      'Why *this*?\n\n'
      'And the `rest` of it.\n\n'
      'Because *speed* matters.',
    );
    expect(copyParses, 2, reason: 'only the bodies at the ends are parsed');

    // Wholly inside the quote: its words, not quoted.
    await _select(tester, 'first', 'please');
    await press(
      tester,
      LogicalKeyboardKey.keyC,
      cmd: true,
      shift: true,
      settle: false,
    );
    expect(copied.last, 'first, please');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the menu has Copy and Copy as Markdown; a linked file keeps '
      'its code span', (tester) async {
    final copied = clipboardCopies(tester);
    final d = await _app(
      tester,
      [agentSays('o', 'Open `lib/a.dart` now, then `make test`.')],
      files: ['lib/a.dart'],
    );
    expect(find.text('lib/'), findsOneWidget, reason: 'linked');
    await _select(tester, 'Open', 'test');
    await tester.tapAt(
      _ends(tester, 'then').$1,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    await tester.tap(find.text('Copy as Markdown'));
    await tester.pumpAndSettle();
    expect(copied.last, 'Open `lib/a.dart` now, then `make test`');
    expect(find.text('Copy as Markdown'), findsNothing, reason: 'closed');
    await closeView(tester, d);
  }, variant: onMac);
}
