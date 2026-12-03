import 'package:meta/meta.dart';
import 'package:sumi/src/change/compose.dart';
import 'package:sumi/src/change/rebase.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/line_ending.dart';

/// One replacement in old-document offsets: [from]..[to] becomes [insert];
/// or, built with [Change.ending], an ending-only change of one break.
@immutable
final class Change {
  /// Offsets [from]..[to] of the old document become [insert].
  const new(this.from, this.to, this.insert, {this.endings})
    : endingOnly = false,
      ending = null;

  /// The break at [breakOffset] (the offset of a line's end) keeps its
  /// place and takes [ending]: no text changes, so it maps every offset to
  /// itself, touches nothing and makes no splice (A.3.2, A.7.3).
  const new ending(int breakOffset, LineEnding this.ending)
    : endingOnly = true,
      from = breakOffset,
      to = breakOffset,
      insert = '',
      endings = null;

  /// Whether this is an ending-only change.
  final bool endingOnly;

  /// First old offset replaced.
  final int from;

  /// Old offset just past the replaced units.
  final int to;

  /// Logical text; breaks are `\n`.
  final String insert;

  /// The ending of each `\n` in [insert], in order (a [ChangeSet] keeps
  /// its own unmodifiable copy); null: each takes the
  /// document's dominant ending (A.5), the dominant ending of the document
  /// the set applies to.
  final List<LineEnding>? endings;

  /// The ending an ending-only change gives its break; null otherwise.
  final LineEnding? ending;

  @override
  String toString() => endingOnly
      ? 'Change.ending($from, $ending)'
      : 'Change($from, $to, ${insert.length} units)';
}

/// How a position at a change's edge moves: stays before inserted text, or
/// goes after it.
enum Assoc {
  /// Stays before text inserted at it.
  before,

  /// Goes after text inserted at it.
  after,
}

/// A set of changes to one document, sorted and non-overlapping, in the old
/// document's offsets (CodeMirror 6's ChangeSet).
///
/// Text changes and ending-only changes are kept apart: only text changes
/// move offsets, touch other changes or make line splices.
@immutable
final class ChangeSet {
  /// Throws ArgumentError on overlapping or unsorted changes, offsets past
  /// [lengthBefore], or a `LineEnding.none` in any `Change.endings` (only
  /// the document's last line has none, and an insertion never makes it).
  /// An ending-only change may not sit inside a text change's replaced
  /// range; a text change that replaces nothing with nothing is dropped.
  factory(List<Change> changes, int lengthBefore) {
    final text = <Change>[];
    final endings = <Change>[];
    var lastFrom = 0;
    var maxTo = 0;
    var lastBreak = -1;
    var lengthAfter = lengthBefore;
    for (final c in changes) {
      if (c.from < lastFrom || c.to < c.from || c.to > lengthBefore) {
        throw ArgumentError.value(c, 'changes', 'unsorted or out of range');
      }
      lastFrom = c.from;
      if (c.endingOnly) {
        if (c.from < maxTo || c.from == lastBreak) {
          throw ArgumentError.value(c, 'changes', 'overlaps another change');
        }
        if (c.ending == LineEnding.none) {
          throw ArgumentError.value(c, 'changes', 'a break never takes none');
        }
        lastBreak = c.from;
        endings.add(c);
        continue;
      }
      if (c.from < maxTo || (c.from == lastBreak && c.to > c.from)) {
        throw ArgumentError.value(c, 'changes', 'overlaps another change');
      }
      final ends = c.endings;
      if (ends != null) {
        if (ends.contains(LineEnding.none)) {
          throw ArgumentError.value(c, 'changes', 'a break never takes none');
        }
        if (ends.length != countBreaks(c.insert)) {
          throw ArgumentError.value(c, 'changes', 'one ending per break');
        }
      }
      maxTo = c.to;
      if (c.from == c.to && c.insert.isEmpty) continue;
      // The set keeps its own copy: the caller's list may change later.
      text.add(
        ends == null
            ? c
            : Change(c.from, c.to, c.insert, endings: List.unmodifiable(ends)),
      );
      lengthAfter += c.insert.length - (c.to - c.from);
    }
    return ChangeSet.trusted(text, endings, lengthBefore, lengthAfter);
  }

  /// No change to a document of [length].
  factory empty(int length) =>
      ChangeSet.trusted(const [], const [], length, length);

  /// Changes already checked, as compose and rebase build them: [text]
  /// sorted with each `to` at or before the next `from`, [endings] sorted
  /// and outside every replaced range.
  @internal
  new trusted(
    List<Change> text,
    List<Change> endings,
    this.lengthBefore,
    this.lengthAfter,
  ) : textChanges = List.unmodifiable(text),
      endingChanges = List.unmodifiable(endings),
      changes = List.unmodifiable(_merged(text, endings));

  /// Length of the document the changes apply to.
  final int lengthBefore;

  /// Length of the document they produce.
  final int lengthAfter;

  /// The text changes, sorted.
  @internal
  final List<Change> textChanges;

  /// The ending-only changes, sorted.
  @internal
  final List<Change> endingChanges;

  /// Whether there is no change at all (ending-only changes count).
  bool get isEmpty => changes.isEmpty;

  /// The changes, sorted (an unmodifiable list); at one offset a text
  /// change comes before an ending-only change.
  final List<Change> changes;

  /// The document after the changes. O(changes × log n + inserted);
  /// through `CodeDocument.replace` and `CodeDocument.withEnding`.
  CodeDocument apply(CodeDocument doc) {
    if (doc.length != lengthBefore) {
      throw ArgumentError.value(doc, 'doc', 'length is not $lengthBefore');
    }
    final dominant = doc.dominantEnding;
    var out = doc;
    // Last first, so earlier offsets still hold; at one offset the ending
    // goes first, before an insertion there moves its break.
    for (var i = changes.length - 1; i >= 0; i--) {
      final c = changes[i];
      if (c.endingOnly) {
        final line = out.lineAt(c.from);
        if (line == out.lineCount - 1 || out.lineEnd(line) != c.from) {
          throw ArgumentError.value(c, 'changes', 'no line break there');
        }
        out = out.withEnding(line, c.ending!);
      } else {
        final ends = c.endings ?? List.filled(countBreaks(c.insert), dominant);
        out = out.replace(c.from, c.to, c.insert, ends);
      }
    }
    return out;
  }

  /// The changes that undo this one on the document it produces; keeps the
  /// endings of the breaks it removes from [before], so undo is byte exact
  /// (CH1).
  ChangeSet invert(CodeDocument before) {
    if (before.length != lengthBefore) {
      throw ArgumentError.value(
        before,
        'before',
        'length is not $lengthBefore',
      );
    }
    final text = <Change>[];
    final endings = <Change>[];
    var delta = 0;
    var e = 0;
    for (final c in textChanges) {
      for (; e < endingChanges.length && endingChanges[e].from < c.from; e++) {
        endings.add(_restored(before, endingChanges[e], delta));
      }
      final from = c.from + delta;
      text.add(
        Change(
          from,
          from + c.insert.length,
          before.slice(c.from, c.to),
          endings: _removedEndings(before, c.from, c.to),
        ),
      );
      delta += c.insert.length - (c.to - c.from);
    }
    for (; e < endingChanges.length; e++) {
      endings.add(_restored(before, endingChanges[e], delta));
    }
    return ChangeSet.trusted(text, endings, lengthAfter, lengthBefore);
  }

  /// This, then [next] (which applies to this one's result).
  ChangeSet compose(ChangeSet next) => composeSets(this, next);

  /// [pos] in the new document; a position inside a deleted range lands at
  /// the change's new start ([Assoc.before]) or new end ([Assoc.after]).
  /// A position at a replaced range's start goes to its new end only with
  /// [Assoc.after]; one at its end always goes to its new end.
  int mapPos(int pos, {Assoc assoc = Assoc.before}) {
    var delta = 0;
    for (final c in textChanges) {
      if (c.from > pos) break;
      final newFrom = c.from + delta;
      if (c.to > pos || (c.from == pos && c.to == pos)) {
        if (assoc == Assoc.before) return newFrom;
        if (c.to > pos) return newFrom + c.insert.length;
      }
      delta += c.insert.length - (c.to - c.from);
    }
    return pos + delta;
  }

  /// This change set rebased over [other] (both on the same document); null
  /// when a change of this one intersects or touches a change of [other].
  /// Ending-only changes of either side never touch.
  ChangeSet? mapOver(ChangeSet other) => rebasePair(this, other)?.$1;

  /// Whether any change intersects or touches one of [other]'s (same
  /// document); ending-only changes never do.
  bool touches(ChangeSet other) => setsTouch(this, other);

  /// Whole-line view of the changes on [before] (A.3.2): each text change
  /// replaces its old lines `lineAt(from)..lineAt(to)` with
  /// `1 + breaks inserted` new lines; splices on shared or adjacent lines
  /// merge. Ending-only changes make none.
  LineSplices splices(CodeDocument before) {
    if (textChanges.isEmpty) return LineSplices.none;
    final out = <LineSplice>[];
    var first = -1;
    var last = -1;
    var delta = 0;
    void flush() {
      if (first < 0) return;
      final count = last - first + 1;
      out.add(LineSplice(first, count, count + delta));
    }

    for (final c in textChanges) {
      final l0 = before.lineAt(c.from);
      final l1 = c.to == c.from ? l0 : before.lineAt(c.to);
      final d = countBreaks(c.insert) - (l1 - l0);
      if (first >= 0 && l0 <= last + 1) {
        if (l1 > last) last = l1;
        delta += d;
      } else {
        flush();
        first = l0;
        last = l1;
        delta = d;
      }
    }
    flush();
    return LineSplices(out);
  }

  @override
  String toString() =>
      'ChangeSet($lengthBefore -> $lengthAfter, ${changes.length} changes)';
}

/// The `\n`s in [text] from [start] to [end].
@internal
int countBreaks(String text, [int start = 0, int? end]) {
  final stop = end ?? text.length;
  var n = 0;
  for (var i = start; i < stop; i++) {
    if (text.codeUnitAt(i) == 0x0A) n++;
  }
  return n;
}

/// [text] and [endings] in one sorted list, a text change first at a tie.
List<Change> _merged(List<Change> text, List<Change> endings) {
  if (endings.isEmpty) return text;
  if (text.isEmpty) return endings;
  final out = <Change>[];
  var i = 0;
  var j = 0;
  while (i < text.length || j < endings.length) {
    if (j == endings.length ||
        (i < text.length && text[i].from <= endings[j].from)) {
      out.add(text[i++]);
    } else {
      out.add(endings[j++]);
    }
  }
  return out;
}

/// The ending-only change putting back the ending [c] replaced, at its
/// break's offset after the text changes before it ([delta]).
Change _restored(CodeDocument before, Change c, int delta) =>
    Change.ending(c.from + delta, before.lineEnding(before.lineAt(c.from)));

/// The endings of the breaks [from]..[to] of [before] holds, in order;
/// null when it holds none.
List<LineEnding>? _removedEndings(CodeDocument before, int from, int to) {
  List<LineEnding>? out;
  for (var line = before.lineAt(from); before.lineEnd(line) < to; line++) {
    (out ??= []).add(before.lineEnding(line));
  }
  return out;
}
