import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/file_tree.dart' show FileList;
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/editor/blame.dart';
import 'package:nushi/editor/blame_column.dart' show BlameColumn;
import 'package:nushi/editor/blame_gutter.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/preview/preview_path.dart';
import 'package:nushi/settings/settings.dart' show filesBlame;
import 'package:nushi/theme/theme.dart';
import 'package:re_editor/re_editor.dart';
import 'package:sumi/sumi.dart' show CodeText;

import 'blame_cells_test.dart';
import 'change_marks_test.dart' show changeBase, changeShown;
import 'fake_daemon.dart' show FakeDaemon, loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart';

// Blame in the Files pane (issue #78): who last changed each run of a
// file's lines, in a gutter left of its numbers, in the read-only source
// and the editor; asked only while on, again as the file changes or the
// chat commits; a press opens the commit in Changes, or copies its id.

const _pad = EdgeInsets.fromLTRB(28, 22, 28, 28);

Widget _source({
  String text = changeShown,
  Blamed? blamed,
  String? base,
  bool wrap = true,
  Tokens tokens = Tokens.dark,
  ValueChanged<String>? onOpen,
  double width = 640,
  double height = 380,
  Key? key,
}) => themed(
  tokens: tokens,
  RepaintBoundary(
    key: key,
    child: SizedBox(
      width: width,
      height: height,
      child: readOnlyView(
        text,
        path: 'main.go',
        base: base,
        wrap: wrap,
        padding: _pad,
        blame: blamed == null
            ? null
            : BlameShown(blamed, onOpen: onOpen ?? (_) {}),
      ),
    ),
  ),
);

/// The top left of the first line holding [text], in either view.
Offset _at(WidgetTester tester, String text) => lineOf(tester, text).topLeft;

/// What draws a line's Blame: the code view paints its cells and builds
/// an entry on each run's first line; `SourceView` builds every cell.
Finder get _cells => find.byType(codeTextReadOnly ? BlameEntry : BlameCellView);

/// Scrolls the view in sight [dy] further down.
Future<void> _scroll(WidgetTester tester, double dy) async {
  final p = shownScroll(tester);
  p.jumpTo((p.pixels + dy).clamp(0, p.maxScrollExtent));
  await tester.pumpAndSettle();
}

/// The chat's folder on main: Commits lists its last commits.
Object? _onMain(Object input) => switch (input) {
  GetFolderStatusRequest() => GetFolderStatusResponse(
    git: true,
    branch: 'main',
    defaultBase: 'main',
  ),
  _ => null,
};

/// The editor on main.go, its blame [blameRuns] (or [blame] in its
/// place), [answer] first for the rest.
Future<(Daemon, FakeDaemon)> _open(
  WidgetTester tester, {
  Object? blame,
  double width = 1700,
  Brightness brightness = Brightness.light,
  Object? Function(Object input)? answer = _onMain,
}) async {
  final (d, fake) = await openEditor(
    tester,
    {'main.go': utf8.encode(changeShown)},
    width: width,
    brightness: brightness,
    answer: answer,
    fileDiffs: {
      '/Users/me/nushi/main.go': FileChange(
        path: 'main.go',
        status: 'modified',
        oldText: changeBase,
      ),
    },
  );
  fake.blames['/Users/me/nushi/main.go'] =
      blame ?? GetBlameResponse(runs: blameRuns);
  return (d, fake);
}

Iterable<GetBlameRequest> _asked(FakeDaemon fake) =>
    fake.calls.whereType<GetBlameRequest>();

Finder get _button => find.byTooltip('Show blame');
Finder get _hide => find.byTooltip('Hide blame');

Future<void> _turnOn(WidgetTester tester) async {
  await tester.tap(_button);
  await tester.pumpAndSettle();
}

/// A right-click on the editor's line 2, past its text's start.
Future<void> _rightClickEditor(WidgetTester tester) async {
  final at = onNewEngine
      ? sumiController(tester).globalRectOfLines(1, 1)!.centerLeft +
            const Offset(160, 0)
      : tester.getRect(editorText).topLeft + const Offset(160, 46);
  await tester.tapAt(
    at,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

/// Whether the editor shows its Blame column: re_editor's gutter, or the
/// editable code view's column.
bool _editorBlames(WidgetTester tester) => onNewEngine
    ? tester
          .widget<CodeText>(editableCode)
          .gutters
          .whereType<BlameColumn>()
          .isNotEmpty
    : find.byType(EditorBlame).evaluate().isNotEmpty;

/// The editor's Blame cells, a line each.
List<BlameCell> _editorBlameCells(WidgetTester tester) => onNewEngine
    ? tester
          .widget<CodeText>(editableCode)
          .gutters
          .whereType<BlameColumn>()
          .single
          .cells
    : tester.widget<EditorBlame>(find.byType(EditorBlame)).cells.value;

/// Where the editor's code starts across: re_editor's line numbers, or the
/// code view's first line; a Blame column moves both.
double _editorLeft(WidgetTester tester) => onNewEngine
    ? sumiController(tester).globalRectOfLines(0, 0)!.left
    : tester.getTopLeft(find.byType(DefaultCodeLineNumber)).dx;

/// The goldens' infix for the code view: its images are its own.
String get _sumi => codeTextReadOnly ? 'sumi_' : '';

void main() {
  setUpAll(loadFonts);

  group('the source', () {
    for (final wrap in [true, false]) {
      testWidgets('the code moves once, by the gutter, wrapped $wrap', (
        tester,
      ) async {
        await tester.pumpWidget(_source(wrap: wrap));
        final plain = _at(tester, 'func greet(name').dx;
        await tester.pumpWidget(_source(wrap: wrap, blamed: Blamed.nothing));
        final waiting = _at(tester, 'func greet(name').dx;
        expect(waiting - plain, blameRoom + blameGap);
        await tester.pumpWidget(_source(wrap: wrap, blamed: blamed));
        expect(_at(tester, 'func greet(name').dx, waiting);
        // An entry a run, on its first line, beside it.
        expect(find.byType(BlameEntry), findsNWidgets(6));
        final greet = _at(tester, '// greet says').dy;
        final entry = tester.getTopLeft(find.byType(BlameEntry).at(2)).dy;
        expect(entry, closeTo(greet, 1));
      }, variant: codeViews);
    }

    for (final wrap in [true, false]) {
      testWidgets('a narrow pane: ages alone, the width set by the pane '
          'only, wrapped $wrap', (tester) async {
        // The full gutter would leave the code under blameCodeLeast below
        // 552 wide, whatever the file.
        final long = [for (var i = 0; i < 10000; i++) 'line $i'].join('\n');
        for (final (width, room) in [
          (400.0, blameAgeRoom),
          (551.0, blameAgeRoom),
          (552.0, blameRoom),
        ]) {
          for (final (text, first) in [
            (changeShown, 'func greet(name'),
            (long, 'line 0'),
          ]) {
            await tester.pumpWidget(
              _source(text: text, wrap: wrap, width: width),
            );
            final plain = _at(tester, first).dx;
            await tester.pumpWidget(
              _source(
                text: text,
                wrap: wrap,
                width: width,
                blamed: Blamed.nothing,
              ),
            );
            expect(
              _at(tester, first).dx - plain,
              room + blameGap,
              reason: '$width wide, ${text.length} long',
            );
            if (!codeTextReadOnly) {
              expect(
                tester.getSize(find.byType(BlameCellView).first).width,
                room,
              );
            }
          }
        }
        await tester.pumpWidget(
          _source(wrap: wrap, width: 400, blamed: blamed),
        );
        final x = _at(tester, 'func greet(name').dx;
        await _scroll(tester, 100);
        expect(tester.getTopLeft(_cells.first).dx, 28);
        expect(_at(tester, 'func greet(name').dx, x);
        // The name is in the hover.
        final tip = tester.widget<Tap>(
          find.descendant(
            of: find.byType(BlameEntry).at(2),
            matching: find.byType(Tap),
          ),
        );
        expect(tip.tooltip, contains('Margaret Featherstonehaugh-Applegate'));
      }, variant: codeViews);
    }

    testWidgets("an entry's hover says the commit; a press opens it", (
      tester,
    ) async {
      final opened = <String>[];
      await tester.pumpWidget(_source(blamed: blamed, onOpen: opened.add));
      final tip = tester.widget<Tap>(
        find.descendant(
          of: find.byType(BlameEntry).at(2),
          matching: find.byType(Tap),
        ),
      );
      expect(
        tip.tooltip,
        'Greet by name\n'
        'Margaret Featherstonehaugh-Applegate\n'
        '2026-10-29 09:00\n'
        'b16b00b',
      );
      await tester.tap(find.byType(BlameEntry).at(2));
      expect(opened, [blameGreet]);
      // Lines not committed have no commit to open.
      await tester.tap(find.byType(BlameEntry).last);
      expect(opened, [blameGreet]);
    }, variant: codeViews);

    for (final wrap in [true, false]) {
      testWidgets('10,000 lines: only those in view are built, wrapped '
          '$wrap', (tester) async {
        final text = [for (var i = 0; i < 10000; i++) 'line $i'].join('\n');
        final runs = [
          for (var i = 0; i < 10000; i++)
            blameRun(
              i + 1,
              1,
              i.isEven ? blameStart : blameGreet,
              i.isEven ? 'Ada' : 'Bo',
              const Duration(days: 3),
              'Line',
            ),
        ];
        await tester.pumpWidget(
          _source(text: text, blamed: Blamed(runs, text), wrap: wrap),
        );
        // The code view builds the rows in view and 21 more (B.2).
        final most = codeTextReadOnly ? 50 : 40;
        expect(_cells.evaluate().length, lessThan(most));
        await _scroll(tester, 20000);
        expect(_cells.evaluate().length, lessThan(most));
        expect(find.byType(BlameEntry), findsWidgets);
      }, variant: codeViews);
    }

    for (final (name, tokens) in [
      ('light', Tokens.light),
      ('dark', Tokens.dark),
    ]) {
      testWidgets('the gutter beside change marks, $name', (tester) async {
        await tester.pumpWidget(
          _source(
            blamed: blamed,
            base: changeBase,
            tokens: tokens,
            width: 560,
            height: 300,
            key: const Key('blame'),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byKey(const Key('blame')),
          matchesGoldenFile('goldens/blame_gutter_$_sumi$name.png'),
        );
      }, variant: codeViews);

      testWidgets('the narrow gutter, ages alone, $name', (tester) async {
        await tester.pumpWidget(
          _source(
            blamed: blamed,
            base: changeBase,
            tokens: tokens,
            width: 420,
            height: 300,
            key: const Key('blame'),
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byKey(const Key('blame')),
          matchesGoldenFile('goldens/blame_gutter_narrow_$_sumi$name.png'),
        );
      }, variant: codeViews);
    }
  });

  group('the Files pane', () {
    testWidgets('off at first: asked only once turned on, its gutter in '
        'the editor; off again, gone', (tester) async {
      final (d, fake) = await _open(tester);
      expect(_asked(fake), isEmpty);
      expect(_editorBlames(tester), isFalse);
      final x = _editorLeft(tester);
      final button = tester.getCenter(_button);

      await _turnOn(tester);
      expect(_asked(fake).single.folder, '/Users/me/nushi');
      expect(_asked(fake).single.path, 'main.go');
      expect(_editorBlames(tester), isTrue);
      expect(find.byType(BlameEntry), findsNWidgets(6));
      expect(_editorLeft(tester) - x, blameRoom + blameGap);
      // The button stays where it was, lit.
      expect(tester.getCenter(_hide), button);
      expect(filesBlame.value, isTrue);

      await tester.tap(_hide);
      await tester.pumpAndSettle();
      expect(_editorBlames(tester), isFalse);
      expect(_editorLeft(tester), x);
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets("a narrow window: the editor's gutter shows ages alone", (
      tester,
    ) async {
      final (d, _) = await _open(tester, width: 720);
      final x = _editorLeft(tester);
      await _turnOn(tester);
      expect(find.byType(BlameEntry), findsNWidgets(6));
      expect(_editorLeft(tester) - x, blameAgeRoom + blameGap);
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets('asked again as the file changes or the chat commits, '
        'never while off', (tester) async {
      final (d, fake) = await _open(tester);
      fake.putFile('main.go', utf8.encode('$changeShown// more\n'));
      chatC(d).committed();
      await tester.pumpAndSettle();
      expect(_asked(fake), isEmpty);

      await _turnOn(tester);
      expect(_asked(fake), hasLength(1));
      fake.putFile('main.go', utf8.encode('$changeShown// and more\n'));
      await tester.pumpAndSettle();
      expect(_asked(fake), hasLength(2));
      chatC(d).committed();
      await tester.pumpAndSettle();
      expect(_asked(fake), hasLength(3));
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets('an unsaved line reads as not committed once typing '
        'pauses', (tester) async {
      final (d, _) = await _open(tester);
      await _turnOn(tester);
      final e = editOf(d);
      placeCaret(e, 0, 0);
      await typeIn(tester, e, '// top\n');
      await tester.pump(Waits.typing);
      await tester.pump();
      await tester.pump();
      final cells = _editorBlameCells(tester);
      expect(cells.first.run, isNull);
      expect(cells[1].commit, blameStart);
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets('a rendered file: Blame shows its source; the rendering '
        'shows no Blame and asks none, Blame staying on', (tester) async {
      final (d, fake) = await openEditor(
        tester,
        {'README.md': utf8.encode('# Notes\n\nSome words.\n')},
        open: ['README.md'],
        readOnly: {'README.md'},
      );
      fake.blames['/Users/me/nushi/README.md'] = GetBlameResponse(
        runs: [
          blameRun(1, 3, blameStart, 'Ada', const Duration(days: 3), 'Notes'),
        ],
      );
      await _turnOn(tester);
      expect(filesBlame.value, isTrue);
      expect(find.byType(BlameEntry), findsOneWidget);
      expect(_asked(fake), hasLength(1));

      await tester.tap(find.byType(SourceButton));
      await tester.pumpAndSettle();
      expect(filesBlame.value, isTrue);
      expect(_hide, findsNothing);
      expect(_button, findsOneWidget);
      chatC(d).committed();
      await tester.pumpAndSettle();
      expect(_asked(fake), hasLength(1));
      await endEditor(tester, d);
    }, variant: macCodeViews);

    testWidgets('JSON shown reformatted: no blame, said in the path row, '
        'and no empty gutter', (tester) async {
      final (d, fake) = await openEditor(
        tester,
        {'data.json': utf8.encode('{"a":1,"b":[1,2,3]}\n')},
        open: ['data.json'],
        readOnly: {'data.json'},
      );
      fake.blames['/Users/me/nushi/data.json'] = GetBlameResponse(
        runs: [
          blameRun(1, 1, blameStart, 'Ada', const Duration(days: 3), 'Data'),
        ],
      );
      final before = _at(tester, '"a"');
      await _turnOn(tester);
      expect(
        find.descendant(
          of: find.byType(PathLine),
          matching: find.text('Shown reformatted: no blame'),
        ),
        findsOneWidget,
      );
      expect(find.byType(BlameEntry), findsNothing);
      expect(_at(tester, '"a"'), before);
      await endEditor(tester, d);
    }, variant: macCodeViews);

    testWidgets('"Blaming…" while it takes a moment', (tester) async {
      final answer = Completer<Object>();
      final (d, _) = await _open(tester, blame: answer.future);
      await tester.tap(_button);
      await tester.pump();
      expect(find.text('Blaming…'), findsNothing);
      await tester.pump(Waits.slow);
      expect(find.text('Blaming…'), findsOneWidget);
      answer.complete(GetBlameResponse(runs: blameRuns));
      await tester.pumpAndSettle();
      expect(find.text('Blaming…'), findsNothing);
      expect(find.byType(BlameEntry), findsNWidgets(6));
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets('no blame says why, in the path row, where the marks '
        'say nothing', (tester) async {
      final (d, fake) = await openEditor(tester, {
        'main.go': utf8.encode(changeShown),
      }, answer: _onMain);
      fake.blames['/Users/me/nushi/main.go'] = GetBlameResponse(
        noneReason: 'untracked',
      );
      await _turnOn(tester);
      expect(
        find.descendant(
          of: find.byType(PathLine),
          matching: find.text('Not committed yet'),
        ),
        findsOneWidget,
      );
      expect(find.byType(BlameEntry), findsNothing);
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets("a press opens the commit in Changes' Commits", (tester) async {
      final (d, _) = await _open(
        tester,
        answer: (input) => switch (input) {
          ListCommitsRequest() => ListCommitsResponse(
            commits: [
              Commit(
                hash: blameGreet,
                short: 'b16b00b',
                subject: 'Greet by name',
              ),
            ],
          ),
          _ => _onMain(input),
        },
      );
      await _turnOn(tester);
      await tester.tap(find.byType(BlameEntry).at(2));
      await tester.pumpAndSettle();
      final c = chatC(d);
      expect(c.tab.value, ChatTab.changes);
      expect(c.scope, 'commits');
      expect(c.openCommit, isNull); // Changes took it
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets("one Commits doesn't list: its id copied, and said", (
      tester,
    ) async {
      final copied = clipboardCopies(tester);
      final (d, _) = await _open(tester);
      await _turnOn(tester);
      await tester.tap(find.byType(BlameEntry).first);
      await tester.pumpAndSettle();
      expect(copied, [blameStart]);
      expect(
        find.text('Copied d0d0ca7: Changes’ Commits doesn’t list it'),
        findsOneWidget,
      );
      expect(chatC(d).tab.value, ChatTab.chat);
      await tester.pump(const Duration(seconds: 5));
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets("the source's right-click menu: Show blame turns it on as "
        "the bar's button does, Hide blame off", (tester) async {
      final answer = Completer<Object>();
      final (d, fake) = await _open(tester, blame: answer.future);
      await _rightClickEditor(tester);
      expect(menuItem('Hide blame'), findsNothing);
      await tester.tap(menuItem('Show blame'));
      await tester.pump();
      expect(menuItem('Show blame'), findsNothing, reason: 'the menu shut');
      expect(filesBlame.value, isTrue);
      expect(_asked(fake), hasLength(1));
      // The bar's button lit, and the path row says it's under way.
      await tester.pump(Waits.slow);
      expect(_hide, findsOneWidget);
      expect(find.text('Blaming…'), findsOneWidget);
      answer.complete(GetBlameResponse(runs: blameRuns));
      await tester.pumpAndSettle();
      expect(_editorBlames(tester), isTrue);

      await _rightClickEditor(tester);
      expect(menuItem('Show blame'), findsNothing);
      await tester.tap(menuItem('Hide blame'));
      await tester.pumpAndSettle();
      expect(filesBlame.value, isFalse);
      expect(_editorBlames(tester), isFalse);
      expect(_button, findsOneWidget);
      await endEditor(tester, d);
    }, variant: onMacEngines);

    testWidgets("a rendered file's source: the menu's Blame keeps the "
        'source showing either way', (tester) async {
      final (d, fake) = await openEditor(
        tester,
        {'README.md': utf8.encode('# Notes\n\nSome words.\n')},
        open: ['README.md'],
        readOnly: {'README.md'},
      );
      fake.blames['/Users/me/nushi/README.md'] = GetBlameResponse(
        runs: [
          blameRun(1, 3, blameStart, 'Ada', const Duration(days: 3), 'Notes'),
        ],
      );
      await tester.tap(find.byType(SourceButton));
      await tester.pumpAndSettle();
      Future<void> pick(String label) async {
        await tester.tapAt(
          codeTextReadOnly
              ? pointAt(tester, 'Some words.', dx: 20)
              : tester.getCenter(
                  find.textContaining('Some words.', findRichText: true).first,
                ),
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await tester.tap(menuItem(label));
        await tester.pumpAndSettle();
      }

      await pick('Show blame');
      expect(filesBlame.value, isTrue);
      expect(find.byType(BlameEntry), findsOneWidget);
      expect(_hide, findsOneWidget);
      await pick('Hide blame');
      expect(filesBlame.value, isFalse);
      expect(find.byType(BlameEntry), findsNothing);
      expect(chatC(d).files.sources.contains('README.md'), isTrue);
      await endEditor(tester, d);
    }, variant: macCodeViews);

    testWidgets("Changes' file menu: Blame opens the file with Blame on", (
      tester,
    ) async {
      final (d, fake) = await _open(
        tester,
        answer: (input) => switch (input) {
          GetDiffRequest(:final path, names: false)
              when path.isEmpty && input.base.isEmpty =>
            GetDiffResponse(
              files: [
                FileChange(
                  path: 'main.go',
                  status: 'modified',
                  oldText: changeBase,
                  newText: changeShown,
                  added: 3,
                  removed: 2,
                ),
              ],
            ),
          _ => _onMain(input),
        },
      );
      final c = chatC(d);
      c.tab.value = ChatTab.changes;
      await tester.pumpAndSettle();
      final row = find
          .descendant(
            of: find.byType(FileList),
            matching: find.textContaining('main.go', findRichText: true),
          )
          .first;
      await tester.tap(row, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blame'));
      await tester.pumpAndSettle();
      expect(c.tab.value, ChatTab.chat);
      expect(filesBlame.value, isTrue);
      expect(_asked(fake), hasLength(1));
      expect(_editorBlames(tester), isTrue);
      await endEditor(tester, d);
    }, variant: onMacEngines);
  });

  for (final brightness in Brightness.values) {
    final theme = brightness.name;
    renderTest("renders: the source's right-click menu, Blame off and on, "
        '$theme', (tester) async {
      final (d, _) = await _open(tester, brightness: brightness);
      final app = find.byType(NushiApp);
      final e = onNewEngine ? 'sumi_' : '';
      await _rightClickEditor(tester);
      await render(tester, app, 'blame_menu_${e}off_$theme');
      await tester.tap(menuItem('Show blame'));
      await tester.pumpAndSettle();
      await _rightClickEditor(tester);
      await render(tester, app, 'blame_menu_${e}on_$theme');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await endEditor(tester, d);
    }, variant: onMacEngines);
    for (final width in [1700.0, 720.0]) {
      renderTest('renders: Blame off and on, its hover, ${width.toInt()}, '
          '$theme', (tester) async {
        final (d, _) = await _open(
          tester,
          width: width,
          brightness: brightness,
        );
        final app = find.byType(NushiApp);
        final w = '${onNewEngine ? 'sumi_' : ''}${width.toInt()}';
        await render(tester, app, 'blame_${w}_off_$theme');
        await _turnOn(tester);
        expectTextInside(tester, width);
        await render(tester, app, 'blame_${w}_on_$theme');
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byType(BlameEntry).at(2)));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('Greet by name'), findsOneWidget);
        await render(tester, app, 'blame_${w}_hover_$theme');
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        await mouse.removePointer();
        await endEditor(tester, d);
      }, variant: onMacEngines);
    }
  }
}
