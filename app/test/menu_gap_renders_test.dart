import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// Pictures of a menu hanging from its opener, to look at:
// the Changes bar's Send to agent ▾ and the chat header's ⋯. Only drawn
// (make renders); they use nothing but the fake and taps, so the same
// file draws the moment before a change too.

ReviewComment _comment(String id, int line, String quote, String text) =>
    ReviewComment(
      id: id,
      where: 'uncommitted',
      path: 'oven.go',
      old: false,
      start: line,
      end: line,
      quote: quote,
      text: text,
    );

const _oven =
    'package oven\n\nfunc Bake(loaves int) int {\n\treturn loaves * 2\n}\n';

Future<Daemon> _app(
  WidgetTester tester,
  Brightness b, {
  bool changes = true,
}) async {
  viewport(tester, const Size(1200, 640), brightness: b);
  showDetails.value = false;
  final fake = FakeDaemon([chat('c', 'claude', 'Sourdough')])
    ..answer = (input) => switch (input) {
      GetFolderStatusRequest() => GetFolderStatusResponse(
        git: true,
        branch: 'sourdough',
        defaultBase: 'main',
      ),
      GetDiffRequest() => GetDiffResponse(
        files: [
          FileChange(
            path: 'oven.go',
            oldText: 'package oven\n',
            newText: _oven,
            added: 4,
          ),
        ],
      ),
      _ => null,
    };
  final d = await fake.connect(tester);
  setComments('c', [
    _comment('1', 4, '\treturn loaves * 2', 'Proof it first.'),
    _comment('2', 3, 'func Bake(loaves int) int {', 'Name it BakeAll.'),
  ]);
  final c = d.chats['c']!;
  c.side.value = ChatState('s', c.folder)..title = 'Side';
  c.sideHidden.value = true;
  if (changes) c.tab.value = ChatTab.changes;
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final b in Brightness.values) {
    renderTest("the Changes bar's Send to agent ▾, ${b.name}", (tester) async {
      final d = await _app(tester, b);
      await tester.tap(find.byTooltip('Send to the chat or its side chat'));
      await tester.pumpAndSettle();
      await render(tester, find.byType(NushiApp), 'menu-gap-send-${b.name}');
      await closeView(tester, d);
    }, variant: onMac);

    renderTest("the chat header's ⋯, ${b.name}", (tester) async {
      final d = await _app(tester, b, changes: false);
      await tester.tap(find.byTooltip('Chat menu'));
      await tester.pumpAndSettle();
      await render(tester, find.byType(NushiApp), 'menu-gap-header-${b.name}');
      await closeView(tester, d);
    }, variant: onMac);
  }
}
