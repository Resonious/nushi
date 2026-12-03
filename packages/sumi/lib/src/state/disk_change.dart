// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/model_types.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/line_ending.dart';

/// [edits] on [doc] as one change set: each edit's raw lines replace the
/// old lines' text and terminators, a `\r\n` taking `crlf`, a `\n` `lf`,
/// and a lone `\r` staying a character, as `CodeDocument.fromRaw` reads
/// them. Throws ArgumentError when the edits overlap or are unsorted.
ChangeSet changesOfEdits(CodeDocument doc, List<LineEdit> edits) {
  int startOf(int line) =>
      line < doc.lineCount ? doc.lineStart(line) : doc.length;
  return ChangeSet([
    for (final e in edits)
      _rawChange(
        startOf(e.fromLine),
        startOf(e.toLine),
        e.rawLines.join(),
        0,
        null,
      ),
  ], doc.length);
}

/// The clean change from [doc] to [raw] (A-D16): equal leading and
/// trailing lines, compared by text without terminators, are trimmed (the
/// last line never leads, so the middle always has an old line to anchor
/// on); the middle becomes one change; a line outside the middle whose
/// only change is its terminator becomes an ending-only change. Each line
/// pair compared counts in CoreStats.linesCompared, at most the two
/// documents' line counts together; no line diff.
ChangeSet rereadChanges(CodeDocument doc, String raw) {
  final starts = <int>[0];
  final ends = <int>[];
  final crlf = <bool>[];
  for (var i = raw.indexOf('\n'); i >= 0; i = raw.indexOf('\n', i + 1)) {
    final cr = i > starts.last && raw.codeUnitAt(i - 1) == 0x0D;
    ends.add(cr ? i - 1 : i);
    crlf.add(cr);
    starts.add(i + 1);
  }
  ends.add(raw.length);
  final n = starts.length;
  final m = doc.lineCount;

  bool same(int oldLine, int newLine) {
    CoreStats.linesCompared++;
    final s = starts[newLine];
    final e = ends[newLine];
    if (doc.lineLength(oldLine) != e - s) return false;
    var at = s;
    for (final chunk in doc.lineChunks(oldLine)) {
      if (!raw.startsWith(chunk, at)) return false;
      at += chunk.length;
    }
    return true;
  }

  final most = min(m, n) - 1;
  var p = 0;
  while (p < most && same(p, p)) {
    p++;
  }
  final trailMost = min(m - p, n - p);
  var q = 0;
  while (q < trailMost && same(m - 1 - q, n - 1 - q)) {
    q++;
  }

  LineEnding endingOf(int newLine) =>
      crlf[newLine] ? LineEnding.crlf : LineEnding.lf;
  Change? ending(int oldLine, int newLine) {
    final e = endingOf(newLine);
    return doc.lineEnding(oldLine) == e
        ? null
        : Change.ending(doc.lineEnd(oldLine), e);
  }

  final changes = <Change>[for (var i = 0; i < p; i++) ?ending(i, i)];
  final oldTo = m - q;
  final newTo = n - q;
  if (p < oldTo || p < newTo) {
    changes.add(
      _rawChange(
        doc.lineStart(p),
        oldTo < m ? doc.lineStart(oldTo) : doc.length,
        raw,
        starts[p],
        newTo < n ? starts[newTo] : raw.length,
      ),
    );
  }
  return ChangeSet([
    ...changes,
    for (var j = 0; j < q - 1; j++) ?ending(oldTo + j, newTo + j),
  ], doc.length);
}

/// A change of [from]..[to] to [raw]'s units [start]..[end] (the whole
/// rest when [end] is null), its breaks with their own endings.
Change _rawChange(int from, int to, String raw, int start, int? end) {
  final stop = end ?? raw.length;
  final text = StringBuffer();
  final endings = <LineEnding>[];
  var at = start;
  for (var i = raw.indexOf('\n', start); i >= 0 && i < stop;) {
    final cr = i > at && raw.codeUnitAt(i - 1) == 0x0D;
    text
      ..write(raw.substring(at, cr ? i - 1 : i))
      ..write('\n');
    endings.add(cr ? LineEnding.crlf : LineEnding.lf);
    at = i + 1;
    i = raw.indexOf('\n', at);
  }
  text.write(raw.substring(at, stop));
  return Change(from, to, text.toString(), endings: endings);
}
