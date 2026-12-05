import 'dart:convert';

import 'package:find/find.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:nushi/preview/preview_text.dart';

import 'fake_daemon.dart' show loadFonts;
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'preview_find_fixture.dart';

// ⌘F in a CSV finds in every record of the file, not only the 500 rows
// its table shows (ADR 0152): a hit in a row not shown counts, and when
// it's the current one the bar says where it is; a key never looks
// through more than a slice of the file.

/// A made-up seed catalogue of 700 rows: "heirloom" in row 3 and row 612,
/// past the 500 shown.
final String _seeds = [
  'variety,kind,notes',
  for (var i = 1; i <= 700; i++)
    switch (i) {
      3 => 'Brandywine,tomato,an heirloom with ribbed fruit',
      612 => 'Golden Bantam,"corn, sweet","an old ""Heirloom"" line"',
      _ => 'Seed $i,mixed,plain',
    },
].join('\n');

Future<Daemon> _open(
  WidgetTester tester,
  String csv, {
  double width = 1700,
  Brightness brightness = Brightness.light,
  bool openBar = true,
}) async {
  final (d, _) = await openEditor(
    tester,
    {'seeds.csv': utf8.encode(csv)},
    open: const ['seeds.csv'],
    width: width,
    brightness: brightness,
  );
  expect(find.byType(CsvTable), findsOne);
  await tester.tap(find.text('variety'));
  await tester.pumpAndSettle();
  if (!openBar) return d;
  await press(tester, LogicalKeyboardKey.keyF, cmd: true);
  await tester.pumpAndSettle();
  return d;
}

/// The bar's line under it, if any.
String? _note(WidgetTester tester) => tester.widget<FindBar>(findBar).note;

void main() {
  setUpAll(loadFonts);

  testWidgets('a hit past the 500 rows shown counts; stepping onto it the '
      'bar says which row, and the table stays as it is', (tester) async {
    final d = await _open(tester, _seeds);
    expect(find.text('The first 500 rows of 700.'), findsOne);
    await look(tester, 'heirloom');
    expect(find.text('1 of 2'), findsOne);
    // Row 612's third cell, unquoted: "an old "Heirloom" line".
    expect(barFind(tester).hits, ['3:2:3', '612:2:8']);
    expect(_note(tester), isNull);
    final at = tester.getRect(find.text('Seed 10'));
    await stepFind(tester);
    expect(find.text('2 of 2'), findsOne);
    expect(_note(tester), 'In row 612, not shown in the table.');
    expect(find.text('In row 612, not shown in the table.'), findsOne);
    expect(tester.getRect(find.text('Seed 10')), at, reason: 'not scrolled');
    expect(find.text('Golden Bantam'), findsNothing);
    await stepFind(tester);
    expect(find.text('1 of 2'), findsOne);
    expect(_note(tester), isNull);
    await stepFind(tester, back: true);
    expect(_note(tester), isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(findBar, findsNothing);
    await endEditor(tester, d);
  }, variant: onMac);

  renderTest('a hit in a row not shown, said under the bar', (tester) async {
    await renderFind(tester, 'find-csv-row-not-shown', (w, b) async {
      final d = await _open(tester, _seeds, width: w, brightness: b);
      await look(tester, 'heirloom');
      await stepFind(tester);
      return d;
    });
  }, variant: onMac);

  testWidgets('in a large file no key looks through more than a slice: '
      'the records are read and searched a slice at a time, and the count '
      'comes once they are', (tester) async {
    // About 4 MB: 60,000 rows, "lark" in every 7th.
    const rows = 60000;
    final csv = [
      'variety,name,notes',
      for (var i = 1; i <= rows; i++)
        '$i,${i % 7 == 0 ? 'Lark' : 'Wren'} $i,${'field notes ' * 5}',
    ].join('\n');
    // A slice, and at most a cell past it.
    const bound = sliceChars + 100;
    final d = await _open(tester, csv, openBar: false);
    // The bar opens: the records' reading begins, a slice of it.
    Search.looked = 0;
    await press(tester, LogicalKeyboardKey.keyF, cmd: true, settle: false);
    expect(Search.looked, inInclusiveRange(1, bound));
    final f = barFind(tester) as LaterFind;
    // Typed while they're read: nothing looked through, the count waits.
    Search.looked = 0;
    tester.testTextInput.enterText('lar');
    expect(Search.looked, lessThanOrEqualTo(bound));
    expect(f.looking, isTrue);
    expect(f.count, '', reason: 'nothing counted yet');
    await tester.pumpAndSettle();
    expect(f.count, '1 of ${rows ~/ 7}');
    // Typed again, all read: the key's own slice, the rest after it.
    Search.looked = 0;
    tester.testTextInput.enterText('lark');
    expect(Search.looked, inInclusiveRange(1, bound));
    expect(f.looking, isTrue);
    await tester.pumpAndSettle();
    expect(f.count, '1 of ${rows ~/ 7}');
    expect(Search.looked, greaterThan(csv.length ~/ 2), reason: 'all of it');
    await endEditor(tester, d);
  }, variant: onMac);
}
