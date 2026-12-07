import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/browser/browser_pane.dart';
import 'package:nushi/chats/chat_header.dart';
import 'package:nushi/chats/chat_view.dart';
import 'package:nushi/chats/side_chat.dart';
import 'package:nushi/files/files_pane.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/terminals/terminal_panel.dart';
import 'package:nushi/transcript/transcript.dart';
import 'package:nushi/window/panes.dart';

import 'browser_fixture.dart' show browserFakes;
import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'right_panes_fixture.dart';

// A pane lying over the transcript (ADR 0123): narrower than it needs at
// its least, it still runs the pane's full height with its own top row,
// and the chat (its header, transcript and terminal) keeps its least width
// under it, covered at its right. The layout is the same either side of
// that line. Two or more never lie over it together: the ones opened
// earliest give way (its amendment of 2026-12-07).

const PanesOpen _three = (
  side: true,
  files: true,
  subagent: false,
  command: false,
  previews: 1,
  browser: 1,
);

const PanesOpen _files = (
  side: false,
  files: true,
  subagent: false,
  command: false,
  previews: 1,
  browser: 0,
);

final Finder _transcript = find.byWidgetPredicate(
  (w) => w is Transcript && w.items == null && w.chat.id == 'c',
);

/// The pane's own top row: its first [PaneHeader].
Finder _topRow(Type pane) => find
    .descendant(of: find.byType(pane), matching: find.byType(PaneHeader))
    .first;

/// Whether [pane]'s backing casts the shadow that falls on the transcript.
bool _shadowed(WidgetTester tester, Type pane) => tester
    .widgetList<DecoratedBox>(
      find.ancestor(of: find.byType(pane), matching: find.byType(DecoratedBox)),
    )
    .any(
      (b) => switch (b.decoration) {
        BoxDecoration(:final boxShadow?) => boxShadow.isNotEmpty,
        _ => false,
      },
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('over the transcript: the pane from the top with its own '
      "rows, the chat's header, transcript and terminal at its least under "
      'it, its shadow on it', (tester) async {
    // 800 for the chat: under the 860 Files needs at its least, and with
    // the sidebar hidden room for it past the title buttons, so it isn't
    // squeezed.
    final (d, _) = await panesApp(
      tester,
      width: windowFor(800, sidebar: false),
      terminal: true,
      open: _files,
    );
    final area = tester.getRect(find.byType(Pane));
    final header = tester.getRect(find.byType(ChatHeader));
    const least = ChatView.leastBesideWide;
    // The header, at the pane's top and its least wide; never across the
    // pane.
    expect(header.top, area.top);
    expect(header.left, area.left);
    expect(header.width, least);
    expect(
      tester.getRect(find.byTooltip('Chat menu')).right,
      header.right - ChatHeader.end,
    );
    // The transcript and the terminal as wide, under it.
    final transcript = tester.getRect(_transcript);
    expect(transcript.left, area.left);
    expect(transcript.width, least);
    final terminal = tester.getRect(find.byType(TerminalPanel));
    expect(terminal.left, area.left);
    expect(terminal.width, least);
    // The pane at its least, to the pane's right edge, from its top to its
    // bottom, its top row level with the header.
    final pane = tester.getRect(find.byType(FilesPane));
    expect(pane.width, 500);
    expect(pane.top, area.top);
    expect(pane.bottom, area.bottom);
    expect(pane.right, area.right);
    final row = tester.getRect(_topRow(FilesPane));
    expect(row.top, header.top);
    expect(row.bottom, header.bottom);
    // It covers the chat's right.
    expect(pane.left, area.left + 800 - 500);
    expect(pane.left, lessThan(header.right));
    expect(_shadowed(tester, FilesPane), isTrue);
    expect(tester.takeException(), isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('three panes in a chat under their least: the ones opened '
      'earliest give way, the rest beside the transcript, not over it', (
    tester,
  ) async {
    // 1400 for the chat: under the 1460 the three need at their least.
    browserFakes();
    final (d, _) = await panesApp(
      tester,
      width: windowFor(1400, sidebar: false),
      open: _three,
    );
    expect(find.byType(SideChat), findsNothing);
    final area = tester.getRect(find.byType(Pane));
    final files = tester.getRect(find.byType(FilesPane));
    final browser = tester.getRect(find.byType(BrowserPane));
    expect(
      files.left - area.left,
      greaterThanOrEqualTo(ChatView.leastBesideWide),
    );
    expect(browser.left, files.right);
    expect(browser.right, area.right);
    expect(_shadowed(tester, FilesPane), isFalse);
    expect(tester.takeException(), isNull);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('stepped a point at a time across the line, the pane and '
      'the header move a point at most, and the header never spans it', (
    tester,
  ) async {
    // Files needs 860 of the chat at its least: the line is at a window of
    // 1128 with the sidebar.
    final line = windowFor(860, sidebar: true);
    final (d, _) = await panesApp(
      tester,
      width: line + 4,
      sidebar: true,
      terminal: true,
      open: _files,
    );
    Rect? files;
    Rect? header;
    for (var w = line + 4; w >= line - 4; w--) {
      viewport(tester, Size(w, 900));
      await tester.pumpAndSettle();
      final area = tester.getRect(find.byType(Pane));
      final f = tester.getRect(find.byType(FilesPane));
      final h = tester.getRect(find.byType(ChatHeader));
      expect(f.top, area.top, reason: 'at $w');
      expect(f.bottom, area.bottom, reason: 'at $w');
      expect(h.top, area.top, reason: 'at $w');
      expect(h.right, lessThanOrEqualTo(f.right));
      if (files != null) {
        expect((f.left - files.left).abs(), lessThanOrEqualTo(1), reason: '$w');
        expect((h.width - header!.width).abs(), lessThanOrEqualTo(1));
      }
      files = f;
      header = h;
    }
    // From the line down, the header keeps the transcript's least.
    expect(header!.width, ChatView.leastBesideWide);
    expect(files!.left, lessThan(header.right));
    expect(tester.takeException(), isNull);
    await closeView(tester, d);
  }, variant: onMac);
}
