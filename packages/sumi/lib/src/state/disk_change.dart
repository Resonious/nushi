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
/// them. Old and new lines are paired from each edit's ends (A.5): an
/// identical line makes no change, one whose only change is its terminator
/// an ending-only change, and only the differing middle a text change.
/// Throws ArgumentError when the edits overlap or are unsorted.
ChangeSet changesOfEdits(CodeDocument doc, List<LineEdit> edits) {
  int startOf(int line) =>
      line < doc.lineCount ? doc.lineStart(line) : doc.length;
  final changes = <Change>[];
  for (final e in edits) {
    final raw = e.rawLines.join();
    final lines = _RawLines(raw);
    final oldCount = e.toLine - e.fromLine;
    final n = lines.count;

    // Whether old line [o] (of the edit) and new line [k] hold the same
    // text; both end in a break, or neither does.
    bool same(int o, int k) {
      CoreStats.linesCompared++;
      final line = e.fromLine + o;
      final oldEnds = line < doc.lineCount - 1;
      if (oldEnds != lines.ended(k)) return false;
      final s = lines.starts[k];
      if (doc.lineLength(line) != lines.ends[k] - s) return false;
      var at = s;
      for (final chunk in doc.lineChunks(line)) {
        if (!raw.startsWith(chunk, at)) return false;
        at += chunk.length;
      }
      return true;
    }

    Change? ending(int o, int k) {
      final line = e.fromLine + o;
      final kind = lines.ending(k);
      return kind == null || doc.lineEnding(line) == kind
          ? null
          : Change.ending(doc.lineEnd(line), kind);
    }

    final most = min(oldCount, n);
    var p = 0;
    while (p < most && same(p, p)) {
      p++;
    }
    var q = 0;
    while (q < most - p && same(oldCount - 1 - q, n - 1 - q)) {
      q++;
    }
    for (var i = 0; i < p; i++) {
      if (ending(i, i) case final c?) changes.add(c);
    }
    if (p < oldCount - q || p < n - q) {
      changes.add(
        _rawChange(
          startOf(e.fromLine + p),
          startOf(e.toLine - q),
          raw,
          p < n ? lines.starts[p] : raw.length,
          n - q < n ? lines.starts[n - q] : raw.length,
        ),
      );
    }
    for (var j = q; j > 0; j--) {
      if (ending(oldCount - j, n - j) case final c?) changes.add(c);
    }
  }
  return ChangeSet(changes, doc.length);
}

/// The lines of an edit's joined raw text: each line's start and text end,
/// and its terminator; a text that ends in a break has no empty last line.
final class _RawLines {
  new(this.raw) {
    var at = 0;
    for (var i = raw.indexOf('\n'); i >= 0; i = raw.indexOf('\n', at)) {
      final cr = i > at && raw.codeUnitAt(i - 1) == 0x0D;
      starts.add(at);
      ends.add(cr ? i - 1 : i);
      crlf.add(cr);
      at = i + 1;
    }
    if (at < raw.length) {
      starts.add(at);
      ends.add(raw.length);
    }
  }

  final String raw;
  final List<int> starts = [];
  final List<int> ends = [];
  final List<bool> crlf = [];

  int get count => starts.length;

  bool ended(int k) => k < crlf.length;

  LineEnding? ending(int k) =>
      !ended(k) ? null : (crlf[k] ? LineEnding.crlf : LineEnding.lf);
}

/// The clean change from [doc] to [raw] (A-D16): equal leading and
/// trailing lines, compared by text without terminators, are trimmed (the
/// last line never leads, so the middle always has an old line to anchor
/// on); the middle becomes one change; a line outside the middle whose
/// only change is its terminator becomes an ending-only change. Each line
/// pair compared counts in CoreStats.linesCompared, at most the two
/// documents' line counts together, and the units the compares read in
/// unitsScanned, at most the two lengths together (K18); no line diff.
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
      // Both sides' units, read once each.
      CoreStats.unitsScanned += 2 * chunk.length;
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
  if (p < oldTo &&
      p < newTo &&
      oldTo < m &&
      newTo < n &&
      doc.lineEnding(oldTo - 1) == endingOf(newTo - 1)) {
    // The middle's last lines end alike: the change stops before that
    // break, so the equal line after it is not among the spliced ones
    // and keeps its laid-out paragraph (K18).
    changes.add(
      _rawChange(
        doc.lineStart(p),
        doc.lineEnd(oldTo - 1),
        raw,
        starts[p],
        ends[newTo - 1],
      ),
    );
  } else if (p < oldTo || p < newTo) {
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
