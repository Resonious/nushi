// In a small window the side panes never lie over the transcript together
// nor narrow below their least (issue 60, ADR 0123's amendment of
// 2026-12-07): where the open panes can't each keep their least beside the
// transcript, the ones opened earliest give way, still open, back once
// there's room or as they're opened again. Renders: `make renders
// TEST=test/narrow_panes_test.dart`.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_area.dart';
import 'package:nushi/chats/chat_panes.dart';
import 'package:nushi/chats/chat_view.dart';
import 'package:nushi/chats/pane_order.dart';
import 'package:nushi/chats/side_chat.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/files/files_pane.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/tasks/subagent_pane.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'panes_app.dart';

/// The side chat, then Files, then (with [third]) a subagent's pane, opened
/// in that order.
PanesOpen _open({required bool third}) => (
  side: true,
  files: true,
  subagent: third,
  command: false,
  previews: 0,
  browser: 0,
);

/// Which of the three panes show, left to right.
List<String> _shown() => [
  if (find.byType(SideChat).evaluate().isNotEmpty) 'side',
  if (find.byType(FilesPane).evaluate().isNotEmpty) 'files',
  if (find.byType(SubagentPane).evaluate().isNotEmpty) 'subagent',
];

/// Checks what every layout keeps: each pane inside the chat area, and two
/// or more beside the transcript, which keeps its least, each at its own
/// least; a lone one lying over it as narrow as its rows fold to
/// (`PaneSpec.squeezed`), or the room.
void _expectRoom(WidgetTester tester) {
  final area = tester.getRect(find.byType(ChatArea));
  final panes = [
    (find.byType(SideChat), ChatPanes.side),
    (find.byType(FilesPane), ChatPanes.files),
    (find.byType(SubagentPane), ChatPanes.subagent),
  ].where((p) => p.$1.evaluate().isNotEmpty).toList();
  expect(panes, isNotEmpty);
  var left = area.right;
  for (final (f, spec) in panes) {
    final r = tester.getRect(f);
    final least = panes.length > 1 ? spec.min : min(spec.squeezed, area.width);
    expect(r.width, greaterThanOrEqualTo(least - 1), reason: spec.name);
    expect(r.left, greaterThanOrEqualTo(area.left - 1), reason: spec.name);
    expect(r.right, lessThanOrEqualTo(area.right + 1), reason: spec.name);
    if (r.left < left) left = r.left;
  }
  if (panes.length < 2) return;
  expect(left - area.left, greaterThanOrEqualTo(ChatView.leastBesideWide - 1));
}

/// Whether the header's Files button is lit.
bool _filesLit(WidgetTester tester) => tester
    .widget<IconTap>(
      find.descendant(
        of: find.byType(FilesButton),
        matching: find.byType(IconTap),
      ),
    )
    .lit;

void main() {
  setUpAll(loadFonts);

  for (final width in [560.0, 720.0, 900.0, 1280.0]) {
    for (final third in [false, true]) {
      final n = third ? 3 : 2;
      testWidgets('$n panes in a ${width.round()} window, the sidebar shown: '
          'the one opened last shows, the rest kept open', (tester) async {
        final (d, _) = await panesApp(
          tester,
          width: width,
          sidebar: true,
          brightness: Brightness.light,
          open: _open(third: third),
        );
        await render(
          tester,
          find.byType(NushiApp),
          'narrow-panes-$n-${width.round()}',
        );
        final c = d.chats['c']!;
        // Side chat and Files at their least need 800 and the transcript
        // 360: none of these windows has that beside the sidebar.
        expect(_shown(), [if (third) 'subagent' else 'files']);
        _expectRoom(tester);
        expect(c.side.value, isNotNull);
        expect(filesOpen(c), isTrue);
        expect(c.givenWay.value, {PaneSlot.side, if (third) PaneSlot.files});
        // The side chat given way says so in the header where it has room
        // (beside a pane), and shows again.
        expect(sideChipShows(c), isTrue);
        // Files given way isn't shown: its button isn't lit, and a press
        // shows it ([filesShown]).
        expect(filesShown(c), !third);
        if (width >= 1280) {
          // Its icon alone, the pane buttons kept, Files' lit while it
          // shows.
          expect(find.byType(SideChip), findsOne);
          expect(tester.widget<SideChip>(find.byType(SideChip)).words, third);
          expect(_filesLit(tester), !third);
        }
        await closeView(tester, d);
      }, variant: onMac);
    }
  }

  renderTest('renders: 3 panes in a 1700 window, all beside', (tester) async {
    final (d, _) = await panesApp(
      tester,
      width: 1700,
      sidebar: true,
      brightness: Brightness.light,
      open: _open(third: true),
    );
    await render(tester, find.byType(NushiApp), 'narrow-panes-3-1700');
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the ones opened earliest give way, not the leftmost', (
    tester,
  ) async {
    final (d, _) = await panesApp(tester, width: 1280, sidebar: true);
    final c = d.chats['c']!;
    showOrHideFiles(c);
    await tester.pumpAndSettle();
    c.side.value = ChatState('s', '/Users/me')..title = 'Side';
    await tester.pumpAndSettle();
    c.openPane('a');
    await tester.pumpAndSettle();
    // Files, the first opened, gives way; the side chat and the subagent's
    // pane fit beside the transcript.
    expect(_shown(), ['side', 'subagent']);
    expect(c.givenWay.value, {PaneSlot.files});
    _expectRoom(tester);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a pane given way is back as it is opened again, and all are '
      'back once there is room', (tester) async {
    final (d, _) = await panesApp(
      tester,
      width: 720,
      sidebar: true,
      open: _open(third: true),
    );
    final c = d.chats['c']!;
    expect(_shown(), ['subagent']);

    // ⇧⌘B (the side chat's chip, which the pane lies over here): it shows,
    // the subagent's pane gives way.
    await toggleSide(tester.element(find.byType(ChatArea)), d, c);
    await tester.pumpAndSettle();
    expect(_shown(), ['side']);
    expect(find.byType(SideChip), findsNothing);
    expect(c.pane.value, 'a');

    // Files' button opens it rather than closing what can't be seen.
    showOrHideFiles(c);
    await tester.pumpAndSettle();
    expect(_shown(), ['files']);
    expect(filesOpen(c), isTrue);
    // Pressed again while it shows, it hides, and the one before is back.
    showOrHideFiles(c);
    await tester.pumpAndSettle();
    expect(filesOpen(c), isFalse);
    expect(_shown(), ['side']);

    // The subagent's card pressed again.
    c.openPane('a');
    await tester.pumpAndSettle();
    expect(_shown(), ['subagent']);

    showOrHideFiles(c);
    viewport(tester, const Size(1700, 900));
    await tester.pumpAndSettle();
    expect(_shown(), ['side', 'files', 'subagent']);
    expect(c.givenWay.value, isEmpty);
    _expectRoom(tester);
    await closeView(tester, d);
  }, variant: onMac);
}
