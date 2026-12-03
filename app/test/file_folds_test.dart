import 'dart:async';
import 'dart:convert';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/file_folds.dart';
import 'package:nushi/file_tabs.dart';
import 'package:nushi/flutter_ui.dart' show Size;
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings.dart';
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'shown_source.dart';

// The folds of each file in the Files pane, kept with its tab across
// launches (spec C.1.4): read and written within their bounds, found
// again by their hashes when the file moved, dropped with their tab, and
// none for pretty-printed JSON. The code view's only: under
// `codeTextReadOnly` false these rows have nothing to check.

const _file = 'src/beds.go';

/// [n] lines of filler, with `func name() {` blocks at the lines given,
/// each holding its body line and closed on the line after.
String _go(int n, Map<int, (String, String)> blocks) {
  final lines = [for (var i = 0; i < n; i++) 'var v$i = $i'];
  for (final MapEntry(key: at, value: (name, body)) in blocks.entries) {
    lines
      ..[at] = 'func $name() {'
      ..[at + 1] = '\t$body()'
      ..[at + 2] = '}';
  }
  return lines.join('\n');
}

/// [n] three-line blocks, each a range.
String _blocks(int n) =>
    [for (var i = 0; i < n; i++) 'func bed$i() {\n\tplant($i)\n}'].join('\n');

/// The app on chat c with its Files pane, its files' text from [files]
/// by path in the chat's folder.
Future<Daemon> _launch(
  WidgetTester tester,
  Map<String, String> files, {
  List<String> others = const [],
  bool editable = false,
}) async {
  viewport(tester, const Size(1700, 900));
  final fake = FakeDaemon([
    chat('c', 'claude', 'Plant the beds'),
    for (final id in others) chat(id, 'claude', 'Water the beds'),
  ]);
  final opened = <StreamController<Object?>>[];
  addTearDown(() {
    for (final s in opened) {
      unawaited(s.close());
    }
  });
  fake
    ..on(
      (input) => switch (input) {
        FindChatFilesRequest(:final paths) => FindChatFilesResponse(
          found: paths,
        ),
        _ => null,
      },
    )
    ..streams = (input) {
      if (input is! WatchChatFileRequest) return null;
      final text = files[input.path] ?? '';
      final s = StreamController<WatchChatFileResponse>()
        ..add(
          WatchChatFileResponse(
            path: '/Users/me/nushi/${input.path}',
            data: utf8.encode(text),
            size: Int64(text.length),
            sha256: editable ? 'b5c6' : '',
            editable: editable,
          ),
        );
      opened.add(s);
      return s.stream;
    };
  filesChats.value = {'c'};
  final d = await fake.connect(tester);
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

/// Opens [path] in chat c's Files pane; its code view's controller once
/// its first scan landed.
Future<CodeTextController> _open(
  WidgetTester tester,
  Daemon d,
  String path,
) async {
  d.chats['c']!.openInFiles(path);
  await tester.pumpAndSettle();
  await flushWork(tester);
  return tester.widget<CodeText>(find.byType(CodeText)).controller;
}

/// The headers [c] has folded.
List<int> _headers(CodeTextController c) => [
  for (final b in c.folds.blocks) b.header,
];

/// [raw]'s folds at [headers] as a code view keeps them.
List<KeptFold> _keptOf(String raw, List<int> headers) {
  final c = CodeTextController(raw, readOnly: true, language: 'go');
  (debugDefaultExecutor! as SyncExecutor).flush();
  for (final h in headers) {
    expect(c.fold(h), isTrue, reason: 'line $h heads a range');
  }
  final kept = c.keptFolds;
  c.dispose();
  return kept;
}

void main() {
  setUpAll(loadFonts);

  group('kept folds', () {
    // What's saved reads back: a file keeps its first 300 folds, a fold
    // of the wrong shape and a part of the wrong type are left out.
    testWidgets('read and written, 300 a file', (tester) async {
      final many = [
        for (var i = 0; i < 400; i++) KeptFold(i * 3, i * 3 + 1, i, i + 1),
      ];
      final read = readFileFolds({
        'c': {
          _file: [for (final f in many) f.toJson()],
          'src/mixed.go': [
            [1, 2, 3, 4],
            [5],
            'no',
            [9, 3, 1, 1],
          ],
          'src/wrong.go': 'nonsense',
        },
        'd': 7,
      });
      expect(read.keys, ['c']);
      expect(read['c']![_file], many.take(mostFolds).toList());
      expect(read['c']!['src/mixed.go'], [const KeptFold(1, 2, 3, 4)]);
      expect(read['c']!.containsKey('src/wrong.go'), isFalse);
      final again = readFileFolds(jsonDecode(jsonEncode(writeFileFolds(read))));
      expect(again, read);
    });

    // A relaunch finds each fold by its hashes within 200 lines of where
    // it was: one moved 150 lines comes back, one moved 250 is dropped,
    // and of two equal headers equally far the one whose first hidden
    // line matches is taken.
    testWidgets('re-anchored by hash within 200 lines, the body hash '
        'breaking a tie', (tester) async {
      if (!codeTextReadOnly) return;
      final was = _go(400, {
        10: ('alpha', 'alpha'),
        100: ('brew', 'steep'),
        300: ('omega', 'omega'),
      });
      final now = _go(600, {
        90: ('brew', 'boil'),
        110: ('brew', 'steep'),
        160: ('alpha', 'alpha'),
        550: ('omega', 'omega'),
      });
      fileTabsKept.value = {
        'c': const KeptTabs([_file], shown: _file),
      };
      fileFoldsKept.value = {
        'c': {
          _file: _keptOf(was, [10, 100, 300]),
        },
      };
      final d = await _launch(tester, {_file: now});
      await flushWork(tester);
      final c = tester.widget<CodeText>(find.byType(CodeText)).controller;
      expect(_headers(c), [110, 160]);
      await closeView(tester, d);
    }, variant: macCodeViews);

    // Of equal headers, a nearer one with another body does not take a
    // moved fold: two lines added above ten `twin` blocks, the fold goes
    // with its body.
    testWidgets('re-anchored to the twin whose body matches', (tester) async {
      if (!codeTextReadOnly) return;
      final was = [for (var i = 0; i < 10; i++) 'func twin() {\n\tplant($i)\n}']
          .join('\n');
      fileTabsKept.value = {
        'c': const KeptTabs([_file], shown: _file),
      };
      fileFoldsKept.value = {
        'c': {
          _file: _keptOf(was, [6]),
        },
      };
      final d = await _launch(tester, {_file: 'var a = 1\nvar b = 2\n$was'});
      await flushWork(tester);
      final c = tester.widget<CodeText>(find.byType(CodeText)).controller;
      expect(_headers(c), [8]);
      await closeView(tester, d);
    }, variant: macCodeViews);

    // A file with more folds than kept keeps the first 300, outermost
    // first; they come back on a relaunch.
    testWidgets('300 a file, outermost first, back after a relaunch', (
      tester,
    ) async {
      if (!codeTextReadOnly) return;
      final raw = _blocks(400);
      var d = await _launch(tester, {_file: raw});
      var c = await _open(tester, d, _file);
      c.foldAll();
      await tester.pump();
      final all = c.keptFolds;
      expect(all.length, greaterThan(mostFolds));
      keepFileFolds(d);
      expect(fileFoldsKept.value['c']![_file], all.take(mostFolds).toList());
      await closeView(tester, d);
      final saved = readSaved();
      fileTabsKept.readFrom(saved);
      fileFoldsKept.readFrom(saved);

      d = await _launch(tester, {_file: raw});
      await flushWork(tester);
      c = tester.widget<CodeText>(find.byType(CodeText)).controller;
      expect(c.keptFolds, all.take(mostFolds).toList());
      await closeView(tester, d);
    }, variant: macCodeViews);

    // A file being edited in the new editor keeps its folds across a
    // relaunch too (spec C.1.4), its edit's controller holding them until
    // its first scan.
    testWidgets('an edited file’s folds, back after a relaunch', (
      tester,
    ) async {
      newCodeEditor.value = true;
      final raw = _go(40, {4: ('dig', 'turn'), 20: ('sow', 'seed')});
      var d = await _launch(tester, {_file: raw}, editable: true);
      d.chats['c']!.openInFiles(_file);
      await tester.pumpAndSettle();
      await flushWork(tester);
      CodeTextController edited() => tester
          .widget<CodeText>(
            find.byWidgetPredicate(
              (w) => w is CodeText && !w.controller.readOnly,
            ),
          )
          .controller;
      var c = edited();
      expect(d.chats['c']!.edits[_file], isNotNull);
      expect(c.fold(20), isTrue);
      await tester.pump();
      final kept = c.keptFolds;
      keepFileFolds(d);
      expect(fileFoldsKept.value['c']![_file], kept);
      await closeView(tester, d);
      final saved = readSaved();
      fileTabsKept.readFrom(saved);
      fileFoldsKept.readFrom(saved);

      d = await _launch(tester, {_file: raw}, editable: true);
      await flushWork(tester);
      c = edited();
      expect(_headers(c), [20]);
      expect(c.keptFolds, kept);
      await closeView(tester, d);
    }, variant: onMac);

    // The chats kept are the last 50 changed, in 64 KiB in all, this
    // chat's among them.
    testWidgets('the last 50 chats, 64 KiB', (tester) async {
      if (!codeTextReadOnly) return;
      fileFoldsKept.value = {
        for (var i = 0; i < 60; i++)
          'old$i': {
            'src/old.go': [
              for (var j = 0; j < 200; j++) KeptFold(j * 3, j * 3 + 1, j, i),
            ],
          },
      };
      final d = await _launch(tester, {_file: _blocks(40)});
      final c = await _open(tester, d, _file);
      expect(c.fold(3), isTrue);
      await tester.pump();
      keepFileFolds(d);
      final kept = fileFoldsKept.value;
      expect(kept.length, lessThanOrEqualTo(mostFoldChats));
      expect(kept['c']![_file], hasLength(1));
      expect(
        utf8.encode(jsonEncode(writeFileFolds(kept))).length,
        lessThanOrEqualTo(mostFoldBytes),
      );
      await closeView(tester, d);
    }, variant: macCodeViews);

    // One chat with many files folded whole takes at most its share: it
    // keeps some of its files, and an older chat keeps its folds.
    testWidgets('one chat over the budget keeps the others', (tester) async {
      if (!codeTextReadOnly) return;
      fileFoldsKept.value = {
        'old': {
          'src/old.go': [const KeptFold(3, 4, 1, 2)],
        },
      };
      final raw = _blocks(400);
      final paths = [for (var i = 0; i < 8; i++) 'src/beds$i.go'];
      final d = await _launch(
        tester,
        {for (final p in paths) p: raw},
        others: ['old'],
      );
      expect(fileFoldsKept.value['old'], isNotNull);
      for (final p in paths) {
        final c = await _open(tester, d, p);
        c.foldAll();
        await tester.pump();
      }
      keepFileFolds(d);
      final kept = fileFoldsKept.value;
      expect(kept['old'], isNotNull, reason: 'the older chat keeps its own');
      expect(kept['c'], isNotEmpty, reason: 'this chat keeps some files');
      expect(kept['c']!.length, lessThan(paths.length));
      expect(
        utf8.encode(jsonEncode(writeFileFolds({'c': kept['c']!}))).length,
        lessThanOrEqualTo(mostChatFoldBytes),
      );
      expect(
        utf8.encode(jsonEncode(writeFileFolds(kept))).length,
        lessThanOrEqualTo(mostFoldBytes),
      );
      await closeView(tester, d);
    }, variant: macCodeViews);

    // A tab closing drops its folds, here and from what's saved.
    testWidgets('a tab closing drops its folds', (tester) async {
      if (!codeTextReadOnly) return;
      final d = await _launch(tester, {_file: _blocks(40)});
      final c = await _open(tester, d, _file);
      expect(c.fold(3), isTrue);
      await tester.pump();
      keepFileFolds(d);
      expect(fileFoldsKept.value['c']!.keys, [_file]);
      final chat = d.chats['c']!;
      expect(foldsOf(chat, _file), hasLength(1));
      chat.files.close(chat.files.tabs.value.single);
      await tester.pumpAndSettle();
      expect(foldsOf(chat, _file), isNull);
      expect(fileFoldsKept.value['c'], isNull, reason: 'dropped at once');
      await closeView(tester, d);
    }, variant: macCodeViews);

    // Pretty-printed JSON's lines aren't the file's: its folds aren't
    // kept.
    testWidgets('none for pretty-printed JSON', (tester) async {
      if (!codeTextReadOnly) return;
      const json = 'data/pots.json';
      final d = await _launch(tester, {
        json: '{"pots":[1,2,3],"soil":{"a":1}}',
      });
      final c = await _open(tester, d, json);
      c.foldAll();
      await tester.pump();
      expect(c.folds.isEmpty, isFalse);
      keepFileFolds(d);
      expect(fileFoldsKept.value['c'], isNull);
      await closeView(tester, d);
    }, variant: macCodeViews);
  });
}
