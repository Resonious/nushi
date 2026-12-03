import 'dart:convert';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/file_edit.dart';
import 'package:nushi/file_text.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/merge_lines.dart';
import 'package:nushi/settings.dart';
import 'package:re_editor/re_editor.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart' show CoreStats;

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'ime_helpers.dart';
import 'sumi_edit_helpers.dart';

// The save contract on the new editor (spec C.1.2's new tests, S4): a
// FileEdit on sumi's engine, typed into only through the input channel;
// the contract's new rows that need no typing also run on re_editor's.

/// A file of [lines] numbered lines, LF-ended.
String _numbered(int lines) =>
    [for (var i = 0; i < lines; i++) 'line $i of the sample\n'].join();

/// Each test on the Mac, once on re_editor's engine and once on sumi's
/// (the switch off, then on, before the file opens). Lane (f) folds it
/// into the driver helper's `onMacEngines`.
final class _Engines extends TestVariant<bool> {
  const new();

  @override
  Iterable<bool> get values => const [false, true];

  @override
  String describeValue(bool value) => value ? 'new editor' : 're_editor';

  @override
  Future<TargetPlatform?> setUp(bool value) async {
    final was = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    newCodeEditor.value = value;
    return was;
  }

  @override
  Future<void> tearDown(bool value, TargetPlatform? memento) async =>
      debugDefaultTargetPlatformOverride = memento;
}

/// The line the caret of chat 'c''s edit of main.go is on, in either
/// engine.
int _caretLine(Daemon d) => switch (editOf(d).code) {
  final c? => c.document.lineAt(c.selection.primary.head),
  null => editOf(d).controller.selection.extentIndex,
};

/// Puts [insert] in place of [remove] lines from [line] of chat 'c''s
/// main.go: typed on re_editor's engine; on sumi's, until typing lands
/// (lane (a)), changed outside the save session, which leaves the saved
/// text as it was.
Future<void> _change(
  WidgetTester tester,
  Daemon d,
  int line,
  String insert, {
  int remove = 0,
}) async {
  final e = editOf(d);
  switch (e.code) {
    case final c?:
      c.applyExternal([
        (
          fromLine: line,
          toLine: line + remove,
          rawLines: rawLinesOf(insert)..removeLast(),
        ),
      ]);
    case null:
      e.controller
        ..selection = CodeLineSelection(
          baseIndex: line,
          baseOffset: 0,
          extentIndex: line + remove,
          extentOffset: 0,
        )
        ..replaceSelection(insert);
  }
  await tester.pump();
}

void main() {
  setUpAll(loadFonts);

  group('both engines', () {
    // SV4: the window going inactive saves every edit that can be saved.
    testWidgets('the window going inactive saves the edits', (tester) async {
      final (d, fake) = await openEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      await _change(tester, d, 0, '// main\n');
      expect(fake.writes, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(fake.writes, hasLength(1));
      expect(utf8.decode(fake.writes.single.data), '// main\n$goSource');
      expect(editOf(d).unsaved, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await endEditor(tester, d);
    }, variant: const _Engines());

    // D1: clean is content equality with the saved text: a change and
    // its undoing by hand leave no unsaved dot.
    testWidgets('a change taken back by hand is clean', (tester) async {
      final (d, _) = await openEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      await _change(tester, d, 1, 'x\n');
      expect(unsavedDot, findsOneWidget);
      await _change(tester, d, 1, '', remove: 1);
      expect(unsavedDot, findsNothing);
      expect(editOf(d).unsaved, isFalse);
      await endEditor(tester, d);
    }, variant: const _Engines());

    // R3: a version with no sum (the daemon sent no data) can't be
    // edited and says nothing: no "Read-only:" line.
    testWidgets('no sum is read-only with no line', (tester) async {
      final (d, fake) = await openEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      expect(editOf(d).buffer.perLineEndings, newCodeEditor.value);
      fake.sendWatch(
        'main.go',
        WatchChatFileResponse(
          path: '/Users/me/nushi/main.go',
          size: Int64(goSource.length),
          editable: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(chatC(d).edits.containsKey('main.go'), isFalse);
      expect(notEditable(WatchChatFileResponse(editable: true)), '');
      expect(find.textContaining('Read-only'), findsNothing);
      await endEditor(tester, d);
    }, variant: const _Engines());

    // C4 and K22: a clean file whose line changes on disk keeps the caret
    // on that line, with no line diff.
    testWidgets('a clean change keeps the caret’s line', (tester) async {
      final text = _numbered(40);
      final (d, fake) = await openEditor(tester, {
        'main.go': utf8.encode(text),
      });
      switch (editOf(d).code) {
        case final c?:
          c.selection = CodeSelection.caret(c.document.lineStart(30) + 2);
        case null:
          editOf(d).controller.selection = const CodeLineSelection.collapsed(
            index: 30,
            offset: 2,
          );
      }
      await tester.pump();
      final runs = mergeRuns;
      final lines = text.split('\n')..[30] = 'line 30 changed on disk';
      fake.putFile('main.go', utf8.encode(lines.join('\n')));
      await tester.pumpAndSettle();
      expect(editOf(d).text, lines.join('\n'));
      expect(_caretLine(d), 30);
      expect(mergeRuns, runs);
      expect(editOf(d).unsaved, isFalse);
      await endEditor(tester, d);
    }, variant: const _Engines());
  });

  group('new editor saves', () {
    // C4 and K22's app guard: a clean 20,000-line file whose line 12,000
    // changes on disk keeps the caret on line 12,000, and no line diff
    // runs on the clean path.
    testWidgets('a clean change keeps the caret and runs no diff', (
      tester,
    ) async {
      final text = _numbered(20000);
      final (d, fake) = await openSumiEditor(tester, {
        'main.go': utf8.encode(text),
      });
      final c = await focusSumi(tester);
      c.selection = CodeSelection.caret(c.document.lineStart(12000) + 4);
      await tester.pump();
      final runs = mergeRuns;
      final lines = text.split('\n');
      lines[12000] = 'line 12000 changed on disk';
      fake.putFile('main.go', utf8.encode(lines.join('\n')));
      await tester.pumpAndSettle();
      expect(c.document.lineText(12000), 'line 12000 changed on disk');
      expect(c.document.lineAt(c.selection.primary.head), 12000);
      expect(mergeRuns, runs);
      expect(editOf(d).unsaved, isFalse);
      expect(c.canUndo, isFalse);
      await endEditor(tester, d);
    }, variant: onMac);

    // O27: a save the daemon refuses as over 1 MiB shows its message in
    // the error bar, with Try again.
    testWidgets('a save over 1 MiB shows the daemon’s reason', (tester) async {
      final (d, fake) = await openEditor(
        tester,
        {'main.go': utf8.encode(goSource)},
        answer: (input) => input is WriteChatFileRequest
            ? throw ConnectException(
                Code.invalidArgument,
                'the file is over 1 MiB',
              )
            : null,
      );
      await typeIn(tester, editOf(d), '// more\n');
      // The fake writes every file it holds before asking [answer]: one
      // it no longer holds is answered there, as the daemon refuses it.
      fake.files.remove('main.go');
      await press(tester, LogicalKeyboardKey.keyS, cmd: true);
      expect(find.textContaining('Couldn’t save'), findsOneWidget);
      expect(find.textContaining('over 1 MiB'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(fake.writes, isEmpty);
      await endEditor(tester, d);
    }, variant: onMac);
  });

  // Typed through the input client, which lane (a) builds.
  group('new editor saves, typed', () {
    // R6, R10, W1: a file with both CRLF and LF lines is editable, and a
    // save writes every untouched line's bytes as they were.
    testWidgets('mixed endings are kept byte for byte', (tester) async {
      final bytes = utf8.encode('one\r\ntwo\nthree\r\nfour');
      final (d, fake) = await openSumiEditor(tester, {'main.go': bytes});
      final c = await focusSumi(tester, offset: 7);
      await typeDeltas(tester, 'X');
      expect(editOf(d).unsaved, isTrue);
      await press(tester, LogicalKeyboardKey.keyS, cmd: true);
      expect(fake.writes, hasLength(1));
      expect(
        utf8.decode(fake.writes.single.data),
        'one\r\ntwXo\nthree\r\nfour',
      );
      expect(c.isClean, isTrue);
      expect(editOf(d).unsaved, isFalse);
      await endEditor(tester, d);
    }, variant: onMac);

    // D1: clean is content equality with the saved text: typing x and
    // deleting it leaves no unsaved dot.
    testWidgets('typing and deleting the same text is clean', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      await focusSumi(tester, offset: 3);
      await typeDeltas(tester, 'x');
      expect(unsavedDot, findsOneWidget);
      final v = agreedWindow(tester);
      await sendDeltas(tester, [
        TextEditingDeltaDeletion(
          oldText: v.text,
          deletedRange: TextRange(
            start: v.selection.start - 1,
            end: v.selection.start,
          ),
          selection: TextSelection.collapsed(offset: v.selection.start - 1),
          composing: TextRange.empty,
        ),
      ]);
      expect(unsavedDot, findsNothing);
      expect(editOf(d).unsaved, isFalse);
      await endEditor(tester, d);
    }, variant: onMac);

    // C7 and C8: with a composition open, Use theirs commits it first,
    // then shows the disk's text; nothing is written and there is no undo
    // back.
    testWidgets('Use theirs while composing', (tester) async {
      final (d, fake) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      final c = await focusSumi(tester, offset: goSource.indexOf('println'));
      await typeDeltas(tester, 'x');
      final theirs = goSource.replaceAll('println', 'print');
      fake.putFile('main.go', utf8.encode(theirs));
      await tester.pumpAndSettle();
      expect(find.text('Use theirs'), findsOneWidget);
      await compose(tester, 'に');
      await tester.tap(find.text('Use theirs'));
      await tester.pumpAndSettle();
      expect(c.isComposing, isFalse);
      expect(sumiText(tester), theirs);
      expect(editOf(d).canSave, isFalse);
      expect(fake.writes, isEmpty);
      expect(c.canUndo, isFalse);
      await endEditor(tester, d);
    }, variant: onMac);

    // K12: a save of a document near 1 MiB joins no string of the whole
    // text: the codec encodes its chunks.
    testWidgets('a save joins nothing', (tester) async {
      final text = _numbered(45000);
      expect(text.length, lessThan(1 << 20));
      final (d, fake) = await openSumiEditor(tester, {
        'main.go': utf8.encode(text),
      });
      await focusSumi(tester, offset: 0);
      await typeDeltas(tester, '// top\n');
      CoreStats.unitsJoined = 0;
      await press(tester, LogicalKeyboardKey.keyS, cmd: true);
      expect(fake.writes, hasLength(1));
      expect(CoreStats.unitsJoined, 0);
      expect(utf8.decode(fake.writes.single.data), '// top\n$text');
      await endEditor(tester, d);
    }, variant: onMac);
  }, skip: 'lane (a)');

  // The save session over sumi's engine without its view: a FileEdit the
  // test makes, the watch's messages handed to it. Where a test needs
  // unsaved text it changes the controller's text outside the session
  // (applyExternal leaves the saved snapshot as it was), so the merge and
  // save paths are tested before typing lands.
  group('new engine session', () {
    Future<(FileEdit, FakeDaemon)> session(
      WidgetTester tester,
      String raw,
    ) async {
      final fake = FakeDaemon([])..files['main.go'] = utf8.encode(raw);
      final d = await fake.connect(tester);
      addTearDown(d.dispose);
      final (file, _) = decodeFile(utf8.encode(raw), perLineEndings: true);
      final e = FileEdit(
        d,
        'c',
        'main.go',
        file!,
        sumOf(utf8.encode(raw)),
        newEditor: true,
      );
      addTearDown(e.dispose);
      return (e, fake);
    }

    void disk(FileEdit e, FakeDaemon fake, String raw) {
      fake.files['main.go'] = utf8.encode(raw);
      e.receive(fake.fileNow('main.go'));
    }

    final mixed = [
      for (var i = 0; i < 20; i++) 'line $i${i.isEven ? '\r\n' : '\n'}',
    ];

    // R6: lines ended both ways are editable; C4 and K22: a clean change
    // keeps the caret's line and runs no diff.
    testWidgets('a clean change lands with no diff, endings kept', (
      tester,
    ) async {
      final (e, fake) = await session(tester, mixed.join());
      final c = e.code!;
      expect(e.buffer.perLineEndings, isTrue);
      c.selection = CodeSelection.caret(c.document.lineStart(12) + 3);
      final runs = mergeRuns;
      final theirs = [...mixed]..[12] = 'line twelve\r\n';
      disk(e, fake, theirs.join());
      expect(mergeRuns, runs);
      expect(c.document.toRawString(), theirs.join());
      expect(c.document.lineAt(c.selection.primary.head), 12);
      expect(e.unsaved, isFalse);
      expect(e.merged, isFalse);
      // A disk change with both endings never makes it read-only.
      expect(e.readOnly, isNull);
    });

    // C5, C13, C9: unsaved text and a change apart on disk merge as line
    // edits; the base moves to the disk's, and a save writes every
    // untouched line's bytes as they were.
    testWidgets('a change apart merges, and a save keeps every byte', (
      tester,
    ) async {
      final (e, fake) = await session(tester, mixed.join());
      final c = e.code!
        ..applyExternal([
          (fromLine: 1, toLine: 2, rawLines: ['mine 1\n']),
        ]);
      expect(e.unsaved, isTrue);
      final runs = mergeRuns;
      final theirs = [...mixed]..[10] = 'theirs 10\r\n';
      disk(e, fake, theirs.join());
      expect(mergeRuns, runs + 1);
      expect(e.merged, isTrue);
      expect(e.theirs, isNull);
      final merged = [...theirs]..[1] = 'mine 1\n';
      expect(c.document.toRawString(), merged.join());
      expect(e.baseText, theirs.join().replaceAll('\r\n', '\n'));
      expect(e.unsaved, isTrue);
      CoreStats.unitsJoined = 0;
      expect(await e.save(), isTrue);
      expect(CoreStats.unitsJoined, 0);
      expect(utf8.decode(fake.writes.single.data), merged.join());
      expect(fake.writes.single.baseSha256, sumOf(utf8.encode(theirs.join())));
      expect(e.unsaved, isFalse);
      expect(e.merged, isFalse);
    });

    // C6, C7: a change on the same line is a conflict; Use theirs takes
    // the disk's text with no undo back, and writes nothing.
    testWidgets('a conflict, then Use theirs', (tester) async {
      final (e, fake) = await session(tester, mixed.join());
      final c = e.code!
        ..applyExternal([
          (fromLine: 4, toLine: 5, rawLines: ['mine 4\r\n']),
        ]);
      final theirs = [...mixed]..[4] = 'theirs 4\r\n';
      disk(e, fake, theirs.join());
      expect(e.theirs?.text, theirs.join());
      expect(e.canSave, isFalse);
      expect(c.document.lineText(4), 'mine 4');
      e.useTheirs();
      expect(e.theirs, isNull);
      expect(c.document.toRawString(), theirs.join());
      expect(e.unsaved, isFalse);
      expect(c.canUndo, isFalse);
      expect(fake.writes, isEmpty);
    });

    // D5: the disk taking the editor's own text is a new base, clean.
    testWidgets('the disk with the editor’s text is clean', (tester) async {
      final (e, fake) = await session(tester, 'a\r\nb\n');
      e.code!.applyExternal([
        (fromLine: 1, toLine: 2, rawLines: ['B\n']),
      ]);
      expect(e.unsaved, isTrue);
      disk(e, fake, 'a\r\nB\n');
      expect(e.unsaved, isFalse);
      expect(e.merged, isFalse);
    });

    // R2, R7: past 1 MiB on disk the edit turns read-only, its unsaved
    // text kept; the controller refuses edits until it can be edited
    // again.
    testWidgets('read-only keeps the text and refuses edits', (tester) async {
      final (e, _) = await session(tester, 'a\n');
      final c = e.code!
        ..applyExternal([
          (fromLine: 0, toLine: 1, rawLines: ['edited\n']),
        ]);
      e.receive(WatchChatFileResponse(path: '/x/main.go', tooLarge: true));
      expect(e.readOnly, 'it’s over 1 MiB.');
      expect(c.readOnly, isTrue);
      expect(e.unsaved, isTrue);
      expect(c.document.toRawString(), 'edited\n');
      expect(await e.save(), isFalse);
    });
  });
}
