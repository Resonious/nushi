import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/preview/csv_cells.dart';

/// [text]'s records as the find reads them, [step] characters at a time.
List<List<String>> _cells(String text, int step) {
  final cells = CsvCells(text);
  for (var at = step; !cells.done; at += step) {
    cells.readTo(at);
  }
  final rows = <List<String>>[];
  for (var i = 0; i < cells.length; i++) {
    final (row, _) = cells.place(i);
    if (row == rows.length) rows.add([]);
    rows[row].add(cells.textOf(i));
  }
  return rows;
}

/// The table's reader as it was before the find read records too (a
/// field built as it's read), to hold the new one to.
(List<List<String>>, int) _before(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var fresh = true;
  void endField() {
    row.add(field.toString());
    field.clear();
    fresh = true;
  }

  void endRow() {
    endField();
    rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (quoted) {
      if (c != 0x22) {
        field.writeCharCode(c);
      } else if (i + 1 < text.length && text.codeUnitAt(i + 1) == 0x22) {
        field.writeCharCode(0x22);
        i++;
      } else {
        quoted = false;
      }
      continue;
    }
    switch (c) {
      case 0x22 when fresh:
        quoted = true;
        fresh = false;
      case 0x2C:
        endField();
      case 0x0D when i + 1 < text.length && text.codeUnitAt(i + 1) == 0x0A:
        break;
      case 0x0A || 0x0D:
        endRow();
      default:
        field.writeCharCode(c);
        fresh = false;
    }
  }
  if (!fresh || row.isNotEmpty) endRow();
  return (rows, rows.length);
}

void main() {
  test('every text of up to six of a, comma, quote, line feed and return '
      'reads as before, in the table and in the find, in any slices', () {
    const marks = ['a', ',', '"', '\n', '\r'];
    var texts = [''];
    for (var n = 0; n < 6; n++) {
      texts = [
        for (final t in texts) ...[for (final m in marks) '$t$m'],
      ];
      for (final text in texts) {
        final (rows, count) = _before(text);
        final (now, all) = parseCsv(text);
        expect(now, rows, reason: text);
        expect(all, count, reason: text);
        expect(_cells(text, 1), rows, reason: text);
        expect(_cells(text, 4), rows, reason: text);
      }
    }
  });

  test('the find reads the records the table does, whatever slices it '
      'reads in', () {
    for (final text in [
      '',
      'a',
      'a,b\n1,2\n',
      'a,b\r\n1,2\r\n3',
      'a\rb\r\nc\n\nd',
      'name,notes\n"Doe, Jo","said ""hi""\nthen left"\nx,',
      '"ab"cd,e"f\n"unclosed,still\nin it',
      ',,\n,\n',
    ]) {
      final (rows, count) = parseCsv(text);
      for (final step in [1, 2, 3, 7, 1 << 14]) {
        expect(_cells(text, step), rows, reason: '$text, by $step');
      }
      expect(rows, hasLength(count));
    }
  });

  test("a cell's record and place in it", () {
    final cells = CsvCells('a,b,c\nd\ne,f')..readTo(1 << 20);
    expect(
      [for (var i = 0; i < cells.length; i++) cells.place(i)],
      [(0, 0), (0, 1), (0, 2), (1, 0), (2, 0), (2, 1)],
    );
    expect(cells.costOf(0), 1);
  });
}
