import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/scope_line.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';

import 'fake_daemon.dart';
import 'harness.dart';

const _folder = '/Users/me/Developer/clients/fernwood/tide-ledger';

void main() {
  setUpAll(loadFonts);

  test('cutMiddle keeps a path whole when it fits, else its start and end', () {
    const style = TextStyle(fontSize: 12);
    expect(cutMiddle('~/code', style, 500), '~/code');
    final cut = cutMiddle('~/Developer/clients/fernwood', style, 90);
    expect(cut, contains('…'));
    expect(cut, startsWith('~/'));
    expect(cut, endsWith('d'));
    expect(cut.length, lessThan('~/Developer/clients/fernwood'.length));
  });

  testWidgets('the agent and the folder are filled fields with the agent’s '
      'mark; Tab reaches each and Enter opens its menu', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Tide', folder: _folder)]);
    final d = await fake.connect(tester);
    String? picked;
    viewport(tester, const Size(800, 400));
    await tester.pumpWidget(
      themed(
        ScopeLine(
          daemon: d,
          folder: _folder,
          onFolder: (_) {},
          agent: 'claude',
          onAgent: (a) => picked = a,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(MenuField);
    expect(fields, findsNWidgets(2));
    expect(
      find.descendant(of: fields.first, matching: find.byType(AgentMark)),
      findsOneWidget,
    );
    expect(find.text('For'), findsOneWidget);
    expect(find.text('in'), findsOneWidget);
    expect(find.text('tide-ledger'), findsOneWidget);
    // As high as a field, not a caption.
    expect(
      tester.getSize(fields.first).height,
      tester.getSize(fields.last).height,
    );
    expect(tester.getSize(fields.first).height, greaterThanOrEqualTo(26));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Codex').last);
    await tester.pumpAndSettle();
    expect(picked, 'codex');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('Choose folder…'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    d.dispose();
  });

  testWidgets('short of room, the folder goes under the agent and its path '
      'is cut in the middle, nothing overflowing', (tester) async {
    final fake = FakeDaemon([chat('a', 'claude', 'Tide', folder: _folder)]);
    final d = await fake.connect(tester);
    viewport(tester, const Size(300, 300));
    await tester.pumpWidget(
      themed(
        ScopeLine(
          daemon: d,
          folder: _folder,
          onFolder: (_) {},
          agent: 'claude',
          onAgent: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final fields = find.byType(MenuField);
    expect(
      tester.getTopLeft(fields.last).dy,
      greaterThan(tester.getBottomLeft(fields.first).dy),
    );
    expect(find.text('tide-ledger'), findsOneWidget);
    expect(find.textContaining('…'), findsOneWidget);
    expect(tester.getRect(fields.last).right, lessThanOrEqualTo(300));
    d.dispose();
  });
}
