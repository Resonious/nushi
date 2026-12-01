import 'dart:math';

import 'package:find/find.dart';

// A CSV's records, read by one set of rules for the table and its find:
// the table takes its first rows as strings ([parseCsv]); the find reads
// every record a slice at a time into cells it looks in ([CsvCells]), so
// a hit in a row the table doesn't show still counts (ADR 0152).

/// A CSV text read as RFC 4180 has it (a quoted field holds commas, line
/// breaks and quotes doubled), a piece at a time: each field as where it
/// is in the text, quotes and all ([text] makes its value), and each
/// record's end.
class CsvReader {
  new(this.source);

  /// The whole CSV.
  final String source;

  int _i = 0; // the next character to read
  int _start = 0; // the field's first character
  int _fields = 0; // the fields the record has ended so far
  bool _quoted = false;
  bool _fresh = true; // nothing in the field yet, quotes or not
  bool _ended = false;

  /// Whether the whole text has been read.
  bool get done => _ended;

  /// Reads on to [until] (a character's offset), or to the end: [field]
  /// takes each field's span, [record] each record's end; at the text's
  /// end the last record ends too, unless it has nothing in it.
  void read(
    int until,
    void Function(int start, int end) field,
    void Function() record,
  ) {
    final text = source;
    final to = min(until, text.length);
    while (_i < to) {
      final c = text.codeUnitAt(_i);
      if (_quoted) {
        if (c == 0x22) {
          if (_i + 1 < text.length && text.codeUnitAt(_i + 1) == 0x22) {
            _i++;
          } else {
            _quoted = false;
          }
        }
        _i++;
        continue;
      }
      switch (c) {
        case 0x22 when _fresh:
          _quoted = true;
          _fresh = false;
        case 0x2C:
          field(_start, _i);
          _fields++;
          _start = _i + 1;
          _fresh = true;
        case 0x0D when _i + 1 < text.length && text.codeUnitAt(_i + 1) == 0x0A:
          _endRecord(_i, _i + 2, field, record);
          _i++; // the \n is the break's too
        case 0x0A || 0x0D:
          _endRecord(_i, _i + 1, field, record);
        default:
          _fresh = false;
      }
      _i++;
    }
    if (_i >= text.length && !_ended) {
      _ended = true;
      if (!_fresh || _fields > 0) _endRecord(text.length, 0, field, record);
    }
  }

  void _endRecord(
    int end,
    int next,
    void Function(int start, int end) field,
    void Function() record,
  ) {
    field(_start, end);
    record();
    _start = next;
    _fields = 0;
    _fresh = true;
  }

  /// The value of the field read at [start] to [end]: as it is, or
  /// unquoted, its doubled quotes single (what follows a closing quote is
  /// kept as it is).
  String text(int start, int end) {
    if (start >= end || source.codeUnitAt(start) != 0x22) {
      return source.substring(start, end);
    }
    final value = StringBuffer();
    var quoted = true;
    for (var i = start + 1; i < end; i++) {
      final c = source.codeUnitAt(i);
      if (!quoted) {
        value.writeCharCode(c);
      } else if (c != 0x22) {
        value.writeCharCode(c);
      } else if (i + 1 < end && source.codeUnitAt(i + 1) == 0x22) {
        value.writeCharCode(0x22);
        i++;
      } else {
        quoted = false;
      }
    }
    return value.toString();
  }
}

/// The first [keep] records of [text] read as CSV ([CsvReader]), and how
/// many it has in all; the records past them are only counted.
(List<List<String>>, int) parseCsv(String text, {int keep = 1 << 30}) {
  final reader = CsvReader(text);
  final rows = <List<String>>[];
  var count = 0;
  var row = <String>[];
  reader.read(
    text.length,
    (start, end) {
      if (count < keep) row.add(reader.text(start, end));
    },
    () {
      if (count < keep) {
        rows.add(row);
        row = <String>[];
      }
      count++;
    },
  );
  return (rows, count);
}

/// A CSV's every cell, read a piece at a time ([readTo]), as a find's
/// [Haystack]: a segment is a cell, in the records' order, each charged
/// one more for the comma or break after it.
class CsvCells implements Haystack {
  new(String text) : _reader = CsvReader(text);

  final CsvReader _reader;
  final List<int> _spans = []; // start, end, start, end… a cell's place
  final List<int> _records = []; // each record's first cell
  bool _first = true; // the next cell starts a record

  /// How many characters the CSV has: what [readTo] reads.
  int get size => _reader.source.length;

  /// Whether every record has been read.
  bool get done => _reader.done;

  /// Reads on to the character at [until]; the end of the text when past
  /// it.
  void readTo(int until) => _reader.read(until, (start, end) {
    if (_first) _records.add(_spans.length ~/ 2);
    _first = false;
    _spans.addAll([start, end]);
  }, () => _first = true);

  @override
  int get length => _spans.length ~/ 2;

  @override
  String textOf(int segment) =>
      _reader.text(_spans[segment * 2], _spans[segment * 2 + 1]);

  @override
  int costOf(int segment) => 1;

  /// Cell [segment]'s record (0 the header) and its place in it.
  (int, int) place(int segment) {
    var (lo, hi) = (0, _records.length - 1);
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_records[mid] <= segment) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return (lo, segment - _records[lo]);
  }
}
