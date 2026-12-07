import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/side_chat.dart';
import 'package:nushi/files/files_pane.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/window/pane_title.dart';
import 'package:nushi/window/panes.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'right_panes_fixture.dart';

// A pane narrowed for a narrow window shortens the words in its top row,
// never its buttons, and never runs past its edge (ADR 0123).

void main() {
  setUpAll(loadFonts);

  /// What shows of a [PaneTitle] [width] wide.
  Future<List<String>> shows(WidgetTester tester, double width) async {
    await tester.pumpWidget(
      themed(
        Center(
          child: SizedBox(
            width: width,
            child: const PaneTitle(
              title: Text('Side chat'),
              caption: Text('not added to the chat'),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull, reason: 'at $width');
    return [
      for (final e in find.byType(Text).evaluate())
        if (tester.getSize(find.byWidget(e.widget)).width > 0)
          (e.widget as Text).data!,
    ];
  }

  testWidgets('the caption is cut, then goes, then the title is cut, then '
      'goes', (tester) async {
    expect(await shows(tester, 400), ['Side chat', 'not added to the chat']);
    // Room for the title and a few letters of the caption.
    final title = tester.getSize(find.text('Side chat')).width;
    expect(await shows(tester, title + 8 + PaneTitle.captionLeast), [
      'Side chat',
      'not added to the chat',
    ]);
    final cut = tester.renderObject<RenderParagraph>(
      find.text('not added to the chat'),
    );
    expect(cut.didExceedMaxLines, isTrue);
    expect(await shows(tester, title + 8 + PaneTitle.captionLeast - 1), [
      'Side chat',
    ]);
    expect(await shows(tester, title), ['Side chat']);
    expect(await shows(tester, PaneTitle.titleLeast), ['Side chat']);
    expect(
      tester.renderObject<RenderParagraph>(find.text('Side chat')).size.width,
      lessThanOrEqualTo(PaneTitle.titleLeast),
    );
    expect(await shows(tester, PaneTitle.titleLeast - 1), isEmpty);
    expect(await shows(tester, 0), isEmpty);
  });

  for (final (name, pane, tips) in [
    ('side chat', SideChat, ['Keep as chat', 'End the side chat']),
    ('Files', FilesPane, ['Close']),
  ]) {
    testWidgets('the $name alone narrowed in a narrow window, checked as a '
        'point at a time would: its row keeps every button inside the pane, '
        'and nothing overflows', (tester) async {
      // Two or more give way rather than narrow together (ADR 0123's
      // amendment of 2026-12-07): one alone lies over the transcript and
      // narrows to fit, here down to a 400 window, the sidebar tucked.
      final open = (
        side: pane == SideChat,
        files: pane == FilesPane,
        subagent: false,
        command: false,
        previews: pane == FilesPane ? 1 : 0,
        browser: 0,
      );
      var (d, _) = await panesApp(
        tester,
        width: 1080,
        sidebar: true,
        open: open,
      );
      void check(double w) {
        expect(tester.takeException(), isNull, reason: 'at $w');
        final rect = tester.getRect(find.byType(pane));
        final row = tester.getRect(
          find
              .descendant(
                of: find.byType(pane),
                matching: find.byType(PaneHeader),
              )
              .first,
        );
        for (final tip in tips) {
          final button = find.descendant(
            of: find.byType(pane),
            matching: find.byWidgetPredicate(
              (w) => w is Tooltip && (w.message ?? '').startsWith(tip),
            ),
          );
          final r = tester.getRect(button.first);
          expect(row.contains(r.center), isTrue, reason: '$tip at $w');
          expect(r.right, lessThanOrEqualTo(rect.right), reason: '$tip at $w');
        }
      }

      await narrowing(
        tester,
        from: 1080,
        to: 400,
        check: check,
        reopen: () async {
          await closeView(tester, d);
          (d, _) = await panesApp(
            tester,
            width: 1080,
            sidebar: true,
            open: open,
          );
        },
      );
      await tester.pumpAndSettle();
      await render(
        tester,
        find.byType(NushiApp),
        'pane_title_400_${pane == SideChat ? 'side' : 'files'}',
      );
      await closeView(tester, d);
    }, variant: onMac);
  }
}
