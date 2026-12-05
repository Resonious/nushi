// Each kind of fold in the transcript, reached by Vim mode's cursor and
// opened and closed by its keys (ADR 0157's amendment of 2026-12-05): a
// reply cut by the safeguards, a run of calls and a call in it, a long
// output's "Show all", an answered question, a review's finding, a
// workflow, a compaction's summary and a sent command's output.
//
// A sent message's tags meet their text with no space between, as sent.
// ignore_for_file: missing_whitespace_between_adjacent_strings
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

const _answer = 'Peas go in first, then spinach.';

/// The app on [item] between a question and [_answer], with the mode
/// entered on the answer and the cursor a line up from it: on [item]'s
/// last line.
Future<(Daemon, TranscriptVim)> _above(WidgetTester tester, Item item) async {
  final (d, _) = await vimApp(
    tester,
    items: [
      userSays('u', 'Which seeds go in first?'),
      item,
      agentSays('a', _answer),
    ],
  );
  await tester.tap(
    find.textContaining(_answer, findRichText: true),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await vimEsc(tester);
  final vim = vimOf(d);
  await vimType(tester, 'k');
  return (d, vim);
}

/// The text under the cursor, on to its entry's end.
String _at(WidgetTester tester, TranscriptVim vim) =>
    vimFrom(tester, vim.cursor!);

/// [keys], then the fold's motion to its end.
Future<void> _press(WidgetTester tester, String keys) async {
  await vimType(tester, keys);
  await tester.pumpAndSettle();
}

/// The cursor on [item]'s last line, where [header] starts: `za` shows
/// [body] in what the cursor reads, with the cursor on [header], and `za`
/// folds it away again.
Future<void> _toggles(
  WidgetTester tester,
  Item item, {
  required String header,
  required String body,
}) async {
  final (d, vim) = await _above(tester, item);
  expect(vim.cursor!.entry, item.id);
  expect(_at(tester, vim), startsWith(header));
  expect(vimText(tester, item.id), isNot(contains(body)));
  await _press(tester, 'za');
  expect(vimText(tester, item.id), contains(body));
  expect(_at(tester, vim), startsWith(header));
  expect(vim.hint, isNull);
  await _press(tester, 'za');
  expect(vimText(tester, item.id), isNot(contains(body)));
  expect(_at(tester, vim), startsWith(header));
  await closeView(tester, d);
}

Field _field(List<String> options, String picked) => Field(
  id: 'question_0',
  title: 'Bed',
  description: 'Which bed gets the peas?',
  type: FieldType.FIELD_TYPE_CHOICE,
  options: [for (final o in options) Option(id: o.toLowerCase(), name: o)],
  values: [picked.toLowerCase()],
);

void main() {
  setUpAll(loadFonts);

  testWidgets('a reply the safeguards stopped opens and closes', (
    tester,
  ) async {
    await _toggles(
      tester,
      Item(
        id: 'cut',
        kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
        status: 'stopped_by_safeguards',
        text: 'The first draft of the planting plan.',
      ),
      header: 'Stopped by safeguards',
      body: 'first draft',
    );
  }, variant: onMac);

  testWidgets('a workflow opens to its phases and closes', (tester) async {
    await _toggles(
      tester,
      Item(
        id: 'flow',
        kind: ItemKind.ITEM_KIND_TOOL_CALL,
        tool: 'Workflow',
        title: 'Workflow',
        status: 'completed',
        workflow: Workflow(
          runId: 'wf_1',
          name: 'plant-beds',
          description: 'Sow every bed in three passes',
          state: 'done',
          end: 'completed',
        ),
      ),
      header: 'Workflow: plant-beds',
      body: 'three passes',
    );
  }, variant: onMac);

  testWidgets('a compaction opens to its summary and closes', (tester) async {
    await _toggles(
      tester,
      Item(
        id: 'small',
        kind: ItemKind.ITEM_KIND_NOTICE,
        status: 'compacted',
        title: 'Compacted here',
        text: 'Earlier: the beds were measured and the soil tested.',
      ),
      header: 'Compacted here',
      body: 'soil tested',
    );
  }, variant: onMac);

  testWidgets("a review's finding opens to how it fails and closes", (
    tester,
  ) async {
    await _toggles(
      tester,
      Item(
        id: 'review',
        kind: ItemKind.ITEM_KIND_TOOL_CALL,
        title: 'Review',
        status: 'completed',
        findings: Findings(
          level: 'medium',
          items: [
            Finding(
              file: 'beds/plan.go',
              line: 12,
              shortSummary: 'The bed count can be zero',
              summary: 'The bed count can be zero, and nothing checks it.',
              failureScenario: 'An empty garden divides by zero.',
              category: 'correctness',
            ),
          ],
        ),
      ),
      header: 'beds/plan.go',
      body: 'divides by zero',
    );
  }, variant: onMac);

  testWidgets("a finding with no file closes from inside to its summary's "
      'start, the summary being cut to two lines while closed', (tester) async {
    final summary = [for (var i = 1; i <= 200; i++) 'word$i'].join(' ');
    final (d, vim) = await _above(
      tester,
      Item(
        id: 'review',
        kind: ItemKind.ITEM_KIND_TOOL_CALL,
        title: 'Review',
        status: 'completed',
        findings: Findings(
          level: 'medium',
          items: [
            Finding(
              file: '',
              summary: '$summary END',
              failureScenario: 'An empty garden divides by zero.',
              category: 'correctness',
            ),
          ],
        ),
      ),
    );
    await _press(tester, 'za');
    expect(vimText(tester, 'review'), contains('END'));
    await _press(tester, 'jj');
    expect(_at(tester, vim), isNot(startsWith('word1 ')));
    await _press(tester, 'zc');
    expect(vimText(tester, 'review'), isNot(contains('END')));
    expect(_at(tester, vim), startsWith('word1 '));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a sent command opens to its output and closes', (tester) async {
    await _toggles(
      tester,
      Item(
        id: 'sent',
        kind: ItemKind.ITEM_KIND_USER_MESSAGE,
        text:
            'How full is the shed?\n\n'
            '<bash-input>du -sh shed</bash-input>\n'
            '<bash-stdout>41M shed</bash-stdout><bash-stderr></bash-stderr>'
            '<bash-exit-code>0</bash-exit-code>',
      ),
      header: '! du -sh shed',
      body: '41M shed',
    );
  }, variant: onMac);

  testWidgets('opening a command cut to its first line puts the cursor on '
      "the header's start, not on the text that grows into its place", (
    tester,
  ) async {
    final (d, vim) = await _above(
      tester,
      Item(
        id: 'sent',
        kind: ItemKind.ITEM_KIND_USER_MESSAGE,
        text:
            'How full is the shed?\n\n'
            '<bash-input>du -sh shed\nls -la beds</bash-input>\n'
            '<bash-stdout>41M shed</bash-stdout><bash-stderr></bash-stderr>'
            '<bash-exit-code>0</bash-exit-code>',
      ),
    );
    await _press(tester, r'$');
    expect(_at(tester, vim), startsWith('…'));
    await _press(tester, 'zo');
    expect(vimText(tester, 'sent'), contains('41M shed'));
    expect(_at(tester, vim), startsWith('! du -sh shed\nls -la beds'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("Show all on a long output puts the cursor on the output's "
      'start', (tester) async {
    final output = [for (var i = 1; i <= 12; i++) 'row $i of the bed'];
    final (d, vim) = await _above(
      tester,
      Item(
        id: 'count',
        kind: ItemKind.ITEM_KIND_TOOL_CALL,
        toolKind: 'other',
        title: 'Count the beds',
        status: 'completed',
        input: output.join('\n'),
      ),
    );
    await _press(tester, 'zo');
    for (var i = 0; i < 12 && !_at(tester, vim).startsWith('Show all'); i++) {
      await _press(tester, 'j0');
    }
    expect(_at(tester, vim), startsWith('Show all'));
    await _press(tester, 'zo');
    expect(vimText(tester, 'count'), contains('row 12'));
    expect(_at(tester, vim), startsWith('row 1 of'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a call with nothing to open is no fold: za flashes the '
      'pill', (tester) async {
    final (d, vim) = await _above(
      tester,
      Item(
        id: 'bare',
        kind: ItemKind.ITEM_KIND_TOOL_CALL,
        toolKind: 'read',
        title: 'Read seeds.md',
        status: 'completed',
      ),
    );
    expect(_at(tester, vim), startsWith('Read seeds.md'));
    await _press(tester, 'za');
    expect(vim.hint, VimHint.nothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('an answered question opens from its answer to every option, '
      'the cursor on its title, and closes', (tester) async {
    final item = Item(
      id: 'asked',
      kind: ItemKind.ITEM_KIND_QUESTION,
      status: 'answered',
      text: 'Where do the peas go?',
      fields: [
        _field(['North bed', 'South bed', 'Pots'], 'South bed'),
      ],
    );
    final (d, vim) = await _above(tester, item);
    // The cursor stands on the answer, which folds away as it opens.
    expect(vim.cursor!.entry, 'asked');
    expect(_at(tester, vim), isNot(startsWith('Where')));
    expect(vimText(tester, 'asked'), isNot(contains('North bed')));
    await _press(tester, 'zo');
    expect(vimText(tester, 'asked'), contains('North bed'));
    expect(_at(tester, vim), startsWith('Where do the peas go?'));
    await _press(tester, 'jzc');
    expect(vimText(tester, 'asked'), isNot(contains('North bed')));
    expect(_at(tester, vim), startsWith('Where do the peas go?'));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in a run: zo opens it, then a call in it, and its long '
      "output's Show all; zc closes them one at a time, inside out, the "
      'cursor on each header in turn', (tester) async {
    final output = [for (var i = 1; i <= 12; i++) 'row $i of the bed'];
    final (d, _) = await vimApp(
      tester,
      items: [
        userSays('u', 'Which seeds go in first?'),
        Item(
          id: 'r1',
          kind: ItemKind.ITEM_KIND_TOOL_CALL,
          toolKind: 'other',
          title: 'Count the beds',
          status: 'completed',
          input: output.join('\n'),
        ),
        Item(
          id: 'r2',
          kind: ItemKind.ITEM_KIND_TOOL_CALL,
          toolKind: 'read',
          title: 'Read seeds.md',
          status: 'completed',
          text: 'Peas, then spinach.',
        ),
        agentSays('a', _answer),
      ],
    );
    await tester.tap(
      find.textContaining(_answer, findRichText: true),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    final vim = vimOf(d);
    await vimType(tester, 'k');
    // The run's row: its entry is keyed by its first call.
    expect(vim.cursor!.entry, 'r1');
    final run = _at(tester, vim);
    await _press(tester, 'zo');
    await _press(tester, 'j');
    expect(_at(tester, vim), startsWith('Count the beds'));
    await _press(tester, 'zo');
    for (var i = 0; i < 6 && !_at(tester, vim).startsWith('row'); i++) {
      await _press(tester, 'j0');
    }
    expect(_at(tester, vim), startsWith('row 1 of'));
    expect(vimText(tester, 'r1'), isNot(contains('row 12')));

    await _press(tester, 'za');
    expect(vimText(tester, 'r1'), contains('row 12'));
    expect(_at(tester, vim), startsWith('row 1 of'));
    await _press(tester, '4jzc');
    expect(vimText(tester, 'r1'), isNot(contains('row 12')));
    expect(_at(tester, vim), startsWith('row 1 of'));
    await _press(tester, 'zc');
    expect(vimText(tester, 'r1'), isNot(contains('row 1 of')));
    expect(_at(tester, vim), startsWith('Count the beds'));
    await _press(tester, 'zc');
    expect(vimText(tester, 'r1'), isNot(contains('Count the beds')));
    expect(_at(tester, vim), run);
    await _press(tester, 'zc');
    expect(vim.hint, VimHint.nothing, reason: 'no open fold around');
    await closeView(tester, d);
  }, variant: onMac);
}
