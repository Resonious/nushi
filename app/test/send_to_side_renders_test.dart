import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/changes_bar.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// The Changes bar with review comments to send, with and without a side
// chat, wide and narrow, in both themes: pictures to look at.
void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final b in Brightness.values) {
    for (final width in [1700.0, 720.0]) {
      for (final side in [false, true]) {
        final name =
            'send_side_changes_${side ? 'side' : 'none'}_${width.toInt()}_'
            '${b.name}';
        renderTest(name, (tester) async {
          viewport(tester, Size(width, 640), brightness: b);
          showDetails.value = false;
          final fake = FakeDaemon([chat('c', 'claude', 'Bakery till')])
            ..answer = (input) => switch (input) {
              GetFolderStatusRequest() => GetFolderStatusResponse(
                git: true,
                branch: 'till',
                defaultBase: 'main',
              ),
              GetDiffRequest() => GetDiffResponse(
                files: [
                  FileChange(
                    path: 'till.go',
                    oldText: 'package till\n',
                    newText:
                        'package till\n\nfunc Total(loaves int) int {\n'
                        '\treturn loaves * 4\n}\n',
                    added: 4,
                  ),
                ],
              ),
              _ => null,
            };
          final d = await fake.connect(tester);
          setComments('c', [
            ReviewComment(
              id: '1',
              where: 'uncommitted',
              path: 'till.go',
              old: false,
              start: 4,
              end: 4,
              quote: '\treturn loaves * 4',
              text: 'Rye costs more.',
            ),
          ]);
          final c = d.chats['c']!;
          if (side) c.side.value = ChatState('s', c.folder)..title = 'Side';
          c.tab.value = ChatTab.changes;
          d.select('c');
          await tester.pumpWidget(NushiApp(daemon: d));
          await tester.pumpAndSettle();
          expect(find.byType(ChangesBar), findsOne);
          await render(tester, find.byType(NushiApp), name);
          if (side) {
            // Its ▾'s menu, open.
            await tester.tap(
              find.byTooltip('Send to the chat or its side chat'),
            );
            await tester.pumpAndSettle();
            await render(
              tester,
              find.byType(NushiApp),
              name.replaceFirst('changes', 'menu'),
            );
            await tester.tapAt(Offset.zero);
            await tester.pumpAndSettle();
          }
          // Over the chat's box, the side chat hidden: its link too.
          c
            ..sideHidden.value = true
            ..tab.value = ChatTab.chat;
          await tester.pumpAndSettle();
          await render(
            tester,
            find.byType(NushiApp),
            name.replaceFirst('changes', 'box'),
          );
          d.dispose();
        }, variant: onMac);
      }
    }
  }
}
