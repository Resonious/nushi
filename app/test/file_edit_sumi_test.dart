import 'dart:convert';

import 'package:connectrpc/connect.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/merge_lines.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart' show CoreStats;

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'ime_helpers.dart';
import 'sumi_edit_helpers.dart';

// The save contract on the new editor (spec C.1.2's new tests, S4): a
// FileEdit on sumi's engine, typed into only through the input channel.
// Lane (d) puts FileEdit on the seam; until then these wait.

/// A file of [lines] numbered lines, LF-ended.
String _numbered(int lines) =>
    [for (var i = 0; i < lines; i++) 'line $i of the sample\n'].join();

void main() {
  setUpAll(loadFonts);

  group('new editor saves', () {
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
      await press(tester, LogicalKeyboardKey.keyS, cmd: true);
      expect(find.textContaining('Couldn’t save'), findsOneWidget);
      expect(find.textContaining('over 1 MiB'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(fake.writes, isEmpty);
      await endEditor(tester, d);
    }, variant: onMac);
  }, skip: 'lane (d)');
}
