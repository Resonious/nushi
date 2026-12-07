import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/editor/blame.dart';
import 'package:nushi/editor/blame_gutter.dart' show BlameEntry;
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/preview/preview_entry.dart' show PreviewFile;
import 'package:nushi/settings/settings.dart' show filesBlame, readSaved;

import 'blame_cells_test.dart' show blameRun, blameStart;
import 'fake_daemon.dart' show FakeDaemon, chat, loadFonts;
import 'fake_web_views.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';

// Blame kept (issue #78): once turned on in the Files pane it's on for
// every file the pane shows, in every chat and after a relaunch, until
// it's turned off. Only the file shown is asked of the daemon, and a file
// without Blame (not text) shows none and asks none.

const _go = 'package main\n\nfunc main() {}\n';

/// A file with no extension whose bytes aren't text.
const _blob = [0, 1, 2, 0xff, 0xfe, 0, 7];

/// A one-pixel picture.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

Finder get _show => find.byTooltip('Show blame');
Finder get _hide => find.byTooltip('Hide blame');

/// The files GetBlame was asked of, in order.
List<String> _asked(FakeDaemon fake) => [
  for (final r in fake.calls.whereType<GetBlameRequest>()) r.path,
];

/// The app on main.go, util.go and more.go beside it (each blamed), the
/// blob, a picture, a PDF and notes.md (which renders), with chat 'o' in
/// the same folder; main.go shown.
Future<(Daemon, FakeDaemon)> _open(
  WidgetTester tester, {
  double width = 1700,
}) => openEditor(
  tester,
  {
    for (final f in ['main.go', 'util.go', 'more.go']) f: utf8.encode(_go),
    'blob': _blob,
    'dot.png': _png,
    'paper.pdf': utf8.encode('%PDF-1.4\n%%EOF\n'),
    'notes.md': utf8.encode('# Notes\n\nWhat the parser misses.\n'),
  },
  width: width,
  more: [chat('o', 'claude', 'Write the docs')],
  answer: (input) => input is GetBlameRequest
      ? GetBlameResponse(
          runs: [
            blameRun(1, 3, blameStart, 'Ada', const Duration(days: 3), 'Go'),
          ],
        )
      : null,
);

Future<void> _press(WidgetTester tester, Finder button) async {
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _openIn(WidgetTester tester, Daemon d, String path) async {
  chatC(d).openInFiles(path);
  await tester.pumpAndSettle();
}

/// Quits [d] and launches again on main.go, the prefs read from
/// `app.json` as a new launch reads them.
Future<(Daemon, FakeDaemon)> _relaunch(WidgetTester tester, Daemon d) async {
  await endEditor(tester, d);
  filesBlame.readFrom(readSaved());
  return await _open(tester);
}

void main() {
  setUpAll(loadFonts);

  testWidgets('on stays on for the next file shown, in another chat too; '
      'a tab never shown is never asked', (tester) async {
    final (d, fake) = await _open(tester);
    await _press(tester, _show);
    expect(filesBlame.value, isTrue);
    expect(_asked(fake), ['main.go']);

    // more.go's tab is open but hidden, as a tab put back at launch is.
    final files = chatC(d).files;
    files.tabs.value = [...files.tabs.value, const PreviewFile('more.go')];
    await _openIn(tester, d, 'util.go');
    expect(_asked(fake), ['main.go', 'util.go']);
    expect(_hide, findsOneWidget);
    expect(find.byType(BlameEntry), findsOneWidget);

    d.select('o');
    await tester.pumpAndSettle();
    d.chats['o']!.openInFiles('util.go');
    await tester.pumpAndSettle();
    expect(_asked(fake), ['main.go', 'util.go', 'util.go']);
    expect(_hide, findsOneWidget);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('a file without Blame shows none and asks none; the next '
      'with it shows it', (tester) async {
    final (d, fake) = await _open(tester);
    await _press(tester, _show);
    await _openIn(tester, d, 'blob');
    expect(_asked(fake), ['main.go']);
    expect(_show, findsNothing);
    expect(_hide, findsNothing);
    expect(find.text(NoBlame.binary.label), findsNothing);

    await _openIn(tester, d, 'util.go');
    expect(_asked(fake), ['main.go', 'util.go']);
    expect(_hide, findsOneWidget);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('a picture and a PDF show none and ask none', (tester) async {
    fakeWebViews().embedded = false; // no web view in a test
    final (d, fake) = await _open(tester);
    await _press(tester, _show);
    for (final f in ['dot.png', 'paper.pdf']) {
      await _openIn(tester, d, f);
      expect(_show, findsNothing, reason: f);
      expect(_hide, findsNothing, reason: f);
      expect(find.text(NoBlame.binary.label), findsNothing, reason: f);
    }
    expect(_asked(fake), ['main.go']);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets("Changes' Blame on a file that renders shows its Source "
      'blamed, shown already or not', (tester) async {
    final (d, fake) = await _open(tester);
    final c = chatC(d)..blameInFiles('notes.md');
    await tester.pumpAndSettle();
    expect(filesBlame.value, isTrue);
    expect(c.files.sources, contains('notes.md'));
    expect(_hide, findsOneWidget);
    expect(find.byType(BlameEntry), findsOneWidget);
    expect(_asked(fake), ['notes.md']);

    // Its rendering shown again, Blame still on: the press shows the
    // Source once more, in the view already showing.
    c.files.showSource('notes.md', on: false);
    await tester.pumpAndSettle();
    expect(find.byType(BlameEntry), findsNothing);
    c.blameInFiles('notes.md');
    await tester.pumpAndSettle();
    expect(_hide, findsOneWidget);
    expect(find.byType(BlameEntry), findsOneWidget);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('off stays off for the next file', (tester) async {
    final (d, fake) = await _open(tester);
    await _press(tester, _show);
    await _press(tester, _hide);
    expect(filesBlame.value, isFalse);
    await _openIn(tester, d, 'util.go');
    expect(_asked(fake), ['main.go']);
    expect(_show, findsOneWidget);
    expect(find.byType(BlameEntry), findsNothing);
    await endEditor(tester, d);
  }, variant: onMac);

  testWidgets('kept across a relaunch: on comes back on, off off', (
    tester,
  ) async {
    var (d, fake) = await _open(tester);
    await _press(tester, _show);
    expect(readSaved()['filesBlame'], isTrue);

    (d, fake) = await _relaunch(tester, d);
    expect(filesBlame.value, isTrue);
    expect(_asked(fake), ['main.go']);
    expect(_hide, findsOneWidget);
    expect(find.byType(BlameEntry), findsOneWidget);

    await _press(tester, _hide);
    expect(readSaved()['filesBlame'], isFalse);
    (d, fake) = await _relaunch(tester, d);
    expect(filesBlame.value, isFalse);
    expect(_asked(fake), isEmpty);
    expect(_show, findsOneWidget);
    await endEditor(tester, d);
  }, variant: onMac);

  for (final width in [1700.0, 720.0]) {
    renderTest('renders: Blame kept on for the next file, ${width.round()}', (
      tester,
    ) async {
      final (d, _) = await _open(tester, width: width);
      await _press(tester, _show);
      await _openIn(tester, d, 'util.go');
      expect(_hide, findsOneWidget);
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(NushiApp),
        'blame_kept_${width.round()}',
      );
      // Changes' Blame on Markdown: its source, blamed.
      chatC(d).blameInFiles('notes.md');
      await tester.pumpAndSettle();
      expect(_hide, findsOneWidget);
      await render(
        tester,
        find.byType(NushiApp),
        'blame_kept_markdown_${width.round()}',
      );
      await endEditor(tester, d);
    }, variant: onMac);
  }
}
