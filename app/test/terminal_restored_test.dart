import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/gen/nushi/v1/nushi.connect.client.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/terminals/terminal_panel.dart';
import 'package:nushi/terminals/terminals.dart';

import 'fake_daemon.dart' show FakeDaemon, loadFonts;
import 'fake_shells.dart';
import 'harness.dart';

// A daemon restart ends the terminals' shells but lists their tabs again,
// each with its id, name and folder; a tab's new shell prints the note
// first (ADR 0027's amendment of 2026-12-02). The app knows nothing of it:
// the tabs are listed as any are, and the note is the shell's output.

/// What the daemon prints before a restored tab's new shell's output.
const _note = '\x1b[2m$_said\x1b[0m\r\n';
const _said = "Restored after Nushi restarted. Earlier output wasn't kept.";

Terminal _term(String id, String folder, {String name = ''}) => Terminal(
  id: id,
  chatId: 'chat',
  folder: '/Users/me/garden/$folder',
  shell: 'zsh',
  name: name,
);

final List<Terminal> _tabs = [
  _term('web', 'web'),
  _term('srv', 'api', name: 'dev server'),
  _term('docs', 'docs'),
];

Future<void> _panel(WidgetTester tester, Terminals terms) async {
  await tester.pumpWidget(
    themed(
      TerminalPanel(
        chatId: 'chat',
        terms: terms,
        onHide: () => fail('the panel hid'),
        showChange: (_) async => false,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The text terminal [id] shows.
String _shown(Terminals terms, String id) => terms
    .session(terms.of('chat')!.firstWhere((t) => t.id == id))
    .terminal
    .buffer
    .getText();

/// The daemon restarts: every stream ends, the app reconnects and lists
/// again, and each tab's next attach replays its new shell: the note,
/// then a prompt.
Future<void> _restart(
  WidgetTester tester,
  Terminals terms,
  FakeShells shells,
) async {
  for (final t in _tabs) {
    shells
      ..drops(t.id)
      ..replay[t.id] = '$_note% ';
  }
  terms.stale();
  await tester.pump(const Duration(seconds: 1)); // the session's retry
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);

  testWidgets('after a daemon restart the panel shows the same tabs, the '
      'picked one still picked, its new shell after the note', (tester) async {
    final fake = FakeDaemon([]);
    final shells = FakeShells(fake, terminals: [..._tabs])
      ..replay.addAll({for (final t in _tabs) t.id: 'earlier output\r\n% '});
    final terms = Terminals(NushiServiceClient(fake));
    await _panel(tester, terms);
    terms.show('chat', 'srv');
    await tester.pumpAndSettle();
    expect(_shown(terms, 'srv'), contains('earlier output'));

    await _restart(tester, terms, shells);
    expect(find.text('zsh in web'), findsOneWidget);
    expect(find.text('dev server'), findsOneWidget);
    expect(find.text('zsh in docs'), findsOneWidget);
    expect([for (final t in terms.of('chat')!) t.id], ['web', 'srv', 'docs']);
    expect(terms.active['chat'], 'srv');
    expect(fake.calls.whereType<OpenTerminalRequest>(), isEmpty);
    final shown = _shown(terms, 'srv');
    expect(shown, startsWith(_said));
    expect(shown, isNot(contains('earlier output')));
  });

  // Before: an older daemon lists no tabs after its restart, so the
  // relaunched app's panel opens one new terminal in the chat's folder.
  // After: the tabs come back, the one picked showing the note.
  renderTest('the terminal panel after a restart, before and after', (
    tester,
  ) async {
    viewport(tester, const Size(1700, 320), brightness: Brightness.dark);
    final before = FakeDaemon([]);
    FakeShells(before).newReplay = '% ';
    await _panel(tester, Terminals(NushiServiceClient(before)));
    await render(tester, find.byType(TerminalPanel), 'restored-before');
    await tester.pumpWidget(const SizedBox()); // a panel of its own after

    final after = FakeDaemon([]);
    FakeShells(
      after,
      terminals: [..._tabs],
    ).replay.addAll({for (final t in _tabs) t.id: '$_note% '});
    final terms = Terminals(NushiServiceClient(after));
    await _panel(tester, terms);
    terms.show('chat', 'srv');
    await tester.pumpAndSettle();
    await render(tester, find.byType(TerminalPanel), 'restored-after');
  });
}
