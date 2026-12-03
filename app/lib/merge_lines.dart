import 'dart:typed_data';

import 'package:diff_view/diff_view.dart' show EditOp, myersDiff;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sumi/core.dart' show LineEdit;

/// Past this many lines in the three texts together no merge is tried:
/// Myers' diff keeps memory for every step (diff_box's maxDiffLines).
const _mostLines = 30000;

/// [base] with the changes [mine] and [theirs] each made to it, by lines
/// (ADR 0096): null when a change of one side overlaps or touches one of
/// the other's (a conflict), unless both made the same change there.
/// Texts have `\n` line ends.
String? mergeLines(String base, String mine, String theirs) {
  mergeRuns++;
  if (mine == base) return theirs;
  if (theirs == base || theirs == mine) return mine;
  final b = base.split('\n');
  final m = mine.split('\n');
  final t = theirs.split('\n');
  if (b.length + m.length + t.length > _mostLines) return null;
  final ids = <String, int>{};
  List<int> idsOf(List<String> lines) => [
    for (final l in lines) ids.putIfAbsent(l, () => ids.length),
  ];
  final bi = idsOf(b);
  final hunks = [
    ..._hunks(myersDiff(bi, idsOf(m)), m, mine: true),
    ..._hunks(myersDiff(bi, idsOf(t)), t, mine: false),
  ]..sort((x, y) => x.start.compareTo(y.start));
  final out = <String>[];
  var at = 0;
  var i = 0;
  while (i < hunks.length) {
    // A run of hunks that overlap or touch, from either side.
    final start = hunks[i].start;
    var end = hunks[i].end;
    var j = i + 1;
    while (j < hunks.length && hunks[j].start <= end) {
      if (hunks[j].end > end) end = hunks[j].end;
      j++;
    }
    final run = hunks.sublist(i, j);
    final mines = [
      for (final h in run)
        if (h.mine) h,
    ];
    final theirs = [
      for (final h in run)
        if (!h.mine) h,
    ];
    final List<String> lines;
    if (theirs.isEmpty) {
      lines = _apply(b, start, end, mines);
    } else if (mines.isEmpty) {
      lines = _apply(b, start, end, theirs);
    } else {
      final a = _apply(b, start, end, mines);
      final c = _apply(b, start, end, theirs);
      if (a.length != c.length || !_equal(a, c)) return null;
      lines = a;
    }
    out
      ..addAll(b.sublist(at, start))
      ..addAll(lines);
    at = end;
    i = j;
  }
  out.addAll(b.sublist(at));
  return out.join('\n');
}

/// How many merges ran, a diff each ([mergeLines], [mergeLineEdits]): a
/// clean change from disk runs none (K22's app guard).
@visibleForTesting
int mergeRuns = 0;

/// What a dirty merge does on the new editor (spec C5, C13): `intoMine`,
/// theirs' hunks that mine lacks, in mine's line numbers, for the editor's
/// `applyExternal` (never a run both sides changed alike, which would cut
/// the user's own undo step); `intoBase`, theirs' edits against the base,
/// for the new base (`markSaved(base.apply(intoBase))`, K28). Raw lines
/// keep their terminators: a line takes theirs' ending where theirs
/// changed it and mine did not.
typedef LineMerge = ({List<LineEdit> intoMine, List<LineEdit> intoBase});

/// [base] with the changes [mine] and [theirs] made to it, by line text
/// without terminators (an endings-only change on disk is no text change
/// for the diff), as edits (spec C5, C13); null when a change of one side
/// overlaps or touches one of the other's, unless both made the same
/// change there, or past the lines a merge tries. Each list holds a
/// file's raw lines with their terminators. A line both kept with its
/// text takes theirs' ending where theirs changed it and mine did not; a
/// final newline added or taken away is a change of the last line's
/// text, as no ending-only edit can carry it.
LineMerge? mergeLineEdits(
  List<String> base,
  List<String> mine,
  List<String> theirs,
) {
  mergeRuns++;
  if (base.length + mine.length + theirs.length > _mostLines) return null;
  final ids = <String, int>{};
  List<int> idsOf(List<String> lines) => [
    for (final l in lines) ids.putIfAbsent(_key(l), () => ids.length),
  ];
  final b = idsOf(base);
  final m = _Side(base.length, myersDiff(b, idsOf(mine)), mine, mine: true);
  final t = _Side(base.length, myersDiff(b, idsOf(theirs)), theirs);
  final hunks = [...m.hunks, ...t.hunks]
    ..sort((x, y) => x.start.compareTo(y.start));
  final intoMine = <LineEdit>[];
  final intoBase = <LineEdit>[
    for (final h in t.hunks)
      (fromLine: h.start, toLine: h.end, rawLines: h.lines),
  ];
  var shift = 0; // mine's lines less base's, before the run
  var i = 0;
  while (i < hunks.length) {
    final start = hunks[i].start;
    var end = hunks[i].end;
    var j = i + 1;
    while (j < hunks.length && hunks[j].start <= end) {
      if (hunks[j].end > end) end = hunks[j].end;
      j++;
    }
    final run = hunks.sublist(i, j);
    final mines = [
      for (final h in run)
        if (h.mine) h,
    ];
    final theirsHere = [
      for (final h in run)
        if (!h.mine) h,
    ];
    if (mines.isEmpty) {
      // One side's hunks never touch each other: one of theirs.
      final h = theirsHere.single;
      intoMine.add((
        fromLine: start + shift,
        toLine: end + shift,
        rawLines: h.lines,
      ));
    } else if (theirsHere.isNotEmpty) {
      final a = _apply(base, start, end, mines);
      final c = _apply(base, start, end, theirsHere);
      if (a.length != c.length || !_sameText(a, c)) return null;
    }
    for (final h in mines) {
      shift += h.lines.length - (h.end - h.start);
    }
    i = j;
  }
  // Endings theirs changed on lines both kept.
  for (var line = 0; line < base.length; line++) {
    final k = t.match[line];
    if (k < 0 || _ending(theirs[k]) == _ending(base[line])) continue;
    intoBase.add((fromLine: line, toLine: line + 1, rawLines: [theirs[k]]));
    final at = m.match[line];
    if (at >= 0 && _ending(mine[at]) == _ending(base[line])) {
      intoMine.add((fromLine: at, toLine: at + 1, rawLines: [theirs[k]]));
    }
  }
  return (intoMine: _joined(intoMine), intoBase: _joined(intoBase));
}

/// [text]'s lines, each with its terminator, the last (perhaps empty)
/// without one, as a sumi document's `rawLines` gives them.
List<String> rawLinesOf(String text) {
  final out = <String>[];
  var at = 0;
  for (var i = text.indexOf('\n'); i >= 0; i = text.indexOf('\n', at)) {
    out.add(text.substring(at, i + 1));
    at = i + 1;
  }
  return out..add(text.substring(at));
}

/// A line's key for the diff: its text without its terminator; one with
/// none (the file's last, no final newline) only matches another with
/// none. Decoded text never holds a NUL (`decodeFile`).
String _key(String line) => switch (_ending(line)) {
  '' => '\u0000$line',
  final e => line.substring(0, line.length - e.length),
};

/// [line]'s terminator: `\r\n`, `\n` or none.
String _ending(String line) => line.endsWith('\r\n')
    ? '\r\n'
    : line.endsWith('\n')
    ? '\n'
    : '';

/// [edits] sorted by line, those that meet joined into one, so no two
/// start at one line (an insertion and the line after it). An insertion
/// sorts before an edit of the line it precedes: `List.sort` is not
/// stable past 32 items, so the tie needs its own order.
List<LineEdit> _joined(List<LineEdit> edits) {
  edits.sort(
    (x, y) => x.fromLine != y.fromLine
        ? x.fromLine - y.fromLine
        : x.toLine - y.toLine,
  );
  final out = <LineEdit>[];
  for (final e in edits) {
    if (out.isNotEmpty && out.last.toLine == e.fromLine) {
      final last = out.removeLast();
      out.add((
        fromLine: last.fromLine,
        toLine: e.toLine,
        rawLines: [...last.rawLines, ...e.rawLines],
      ));
    } else {
      out.add(e);
    }
  }
  return out;
}

/// One side's diff from the base: its hunks, the side's raw lines in
/// each, and for each base line the side's line it kept it as (-1 where
/// it changed it).
final class _Side {
  new(int baseLines, List<EditOp> ops, List<String> lines, {this.mine = false})
    : match = Int32List(baseLines)..fillRange(0, baseLines, -1) {
    var i = 0;
    var j = 0;
    for (var k = 0; k < ops.length; k++) {
      if (ops[k] == EditOp.equal) {
        match[i++] = j++;
        continue;
      }
      final start = i;
      final from = j;
      while (k < ops.length && ops[k] != EditOp.equal) {
        if (ops[k] == EditOp.delete) i++;
        if (ops[k] == EditOp.insert) j++;
        k++;
      }
      k--;
      hunks.add((
        start: start,
        end: i,
        lines: lines.sublist(from, j),
        mine: mine,
      ));
    }
  }

  final bool mine;
  final Int32List match;
  final List<_Hunk> hunks = [];
}

/// A change of one side: base's lines from start to end (none, for an
/// insertion) become the side's lines.
typedef _Hunk = ({int start, int end, List<String> lines, bool mine});

List<_Hunk> _hunks(List<EditOp> ops, List<String> other, {required bool mine}) {
  final out = <_Hunk>[];
  var i = 0; // in base
  var j = 0; // in other
  var k = 0;
  while (k < ops.length) {
    if (ops[k] == EditOp.equal) {
      i++;
      j++;
      k++;
      continue;
    }
    final start = i;
    final from = j;
    while (k < ops.length && ops[k] != EditOp.equal) {
      if (ops[k] == EditOp.delete) i++;
      if (ops[k] == EditOp.insert) j++;
      k++;
    }
    out.add((start: start, end: i, lines: other.sublist(from, j), mine: mine));
  }
  return out;
}

/// Base's lines from [start] to [end] with [hunks] (one side's, in order,
/// all inside) applied.
List<String> _apply(List<String> b, int start, int end, List<_Hunk> hunks) {
  final out = <String>[];
  var at = start;
  for (final h in hunks) {
    out
      ..addAll(b.sublist(at, h.start))
      ..addAll(h.lines);
    at = h.end;
  }
  return out..addAll(b.sublist(at, end));
}

bool _equal(List<String> a, List<String> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether raw lines [a] and [b] hold the same text, terminators aside.
bool _sameText(List<String> a, List<String> b) {
  for (var i = 0; i < a.length; i++) {
    if (_key(a[i]) != _key(b[i])) return false;
  }
  return true;
}
