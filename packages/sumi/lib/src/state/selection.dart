import 'package:characters/characters.dart';
import 'package:meta/meta.dart';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';

/// Which side of a soft-wrap edge a caret at that offset draws on: the next
/// row's start (downstream) or the previous row's end (upstream).
enum CaretBias {
  /// The next row's start.
  downstream,

  /// The previous row's end.
  upstream,
}

/// One selected range: [anchor] stays, [head] moves; [goalX] is the pixel
/// x a vertical move aims for (set and read by Part B); [bias] says where a
/// head at a wrap edge is drawn (B.6.2). Pure Dart: the core never reads
/// [goalX]. Equality includes [goalX] and [bias].
@immutable
final class SelectionRange {
  /// From [anchor] to [head], either order.
  const new(
    this.anchor,
    this.head, {
    this.goalX,
    this.bias = CaretBias.downstream,
  });

  /// A collapsed range at [offset].
  const new caret(int offset, {this.bias = CaretBias.downstream})
    : anchor = offset,
      head = offset,
      goalX = null;

  /// The end that stays.
  final int anchor;

  /// The end that moves; the caret.
  final int head;

  /// The pixel x a vertical move aims for; null when none.
  final double? goalX;

  /// Where a head at a wrap edge is drawn.
  final CaretBias bias;

  /// The smaller end.
  int get start => anchor < head ? anchor : head;

  /// The larger end.
  int get end => anchor < head ? head : anchor;

  /// Whether the range is a caret.
  bool get isEmpty => anchor == head;

  /// [start] to [end].
  CodeRange get range => CodeRange(start, end);

  /// This range through [changes], by A.3.3's rules: a non-empty range's
  /// start with `Assoc.after` and end with `Assoc.before` (it collapses
  /// when the change removed it); a caret with `Assoc.after` for text
  /// arriving exactly at it when [external], else `Assoc.before`; [goalX]
  /// cleared and [bias] reset to downstream whenever the head moves. The
  /// line-and-column rule for ends inside lines an external splice
  /// replaces needs the documents: `CodeState.update` applies it for an
  /// `external` event and calls this for every other end.
  SelectionRange map(ChangeSet changes, {required bool external}) {
    if (changes.textChanges.isEmpty) return this;
    int a;
    int h;
    if (isEmpty) {
      a = h = external
          ? _caretAfterArrivals(changes, head)
          : changes.mapPos(head);
    } else {
      final s = changes.mapPos(start, assoc: Assoc.after);
      final e = changes.mapPos(end);
      final (from, to) = s < e ? (s, e) : (e, e);
      (a, h) = anchor < head ? (from, to) : (to, from);
    }
    return SelectionRange(a, h, bias: h == head ? bias : CaretBias.downstream);
  }

  @override
  bool operator ==(Object other) =>
      other is SelectionRange &&
      other.anchor == anchor &&
      other.head == head &&
      other.goalX == goalX &&
      other.bias == bias;

  @override
  int get hashCode => Object.hash(anchor, head, goalX, bias);

  @override
  String toString() => 'SelectionRange($anchor, $head)';
}

/// The selection: a list of ranges with a main one. v1 builds and accepts
/// one range (asserted, SE2); the list is there so more carets need no API
/// change. Equality compares [ranges] element by element and [main].
@immutable
final class CodeSelection {
  /// The selection of [ranges] with [main] the primary. v1 holds one
  /// range: throws ArgumentError otherwise, in every build mode (SE2), so
  /// `ranges[main]` always holds.
  factory(List<SelectionRange> ranges, {int main = 0}) {
    if (ranges.length != 1 || main != 0) {
      throw ArgumentError.value(ranges, 'ranges', 'v1 holds one range');
    }
    return CodeSelection.single(ranges[0]);
  }

  /// The selection of one [range].
  const new single(SelectionRange range) : _primary = range, main = 0;

  /// A caret at [offset].
  factory caret(int offset) =>
      CodeSelection.single(SelectionRange.caret(offset));

  final SelectionRange _primary;

  /// The ranges, length 1 in v1 (an unmodifiable list).
  List<SelectionRange> get ranges => List.unmodifiable([_primary]);

  /// The index of the main range; 0 in v1.
  final int main;

  /// The main range.
  SelectionRange get primary => _primary;

  /// Every range through [changes] (A.3.3).
  CodeSelection map(ChangeSet changes, {required bool external}) {
    final mapped = _primary.map(changes, external: external);
    return identical(mapped, _primary) ? this : CodeSelection.single(mapped);
  }

  /// Every end moved to the nearest grapheme cluster boundary of its line
  /// (start back, end forward; a caret to the nearer boundary, ties back).
  /// A long line is read by its chunks, never joined.
  CodeSelection snapped(CodeDocument doc) {
    final r = _primary;
    int a;
    int h;
    if (r.isEmpty) {
      a = h = _snap(doc, r.head, _Toward.nearer);
    } else {
      final s = _snap(doc, r.start, _Toward.back);
      final e = _snap(doc, r.end, _Toward.forward);
      (a, h) = r.anchor < r.head ? (s, e) : (e, s);
    }
    if (a == r.anchor && h == r.head) return this;
    return CodeSelection.single(SelectionRange(a, h, bias: r.bias));
  }

  @override
  bool operator ==(Object other) =>
      other is CodeSelection &&
      other.main == main &&
      other._primary == _primary;

  @override
  int get hashCode => Object.hash(_primary, main);

  @override
  String toString() => 'CodeSelection($_primary)';
}

/// A caret through an external change: after text inserted exactly at it
/// (it arrives before the caret, A-D14), else mapped as usual.
int _caretAfterArrivals(ChangeSet changes, int pos) {
  var out = changes.mapPos(pos);
  for (final c in changes.textChanges) {
    if (c.from > pos) break;
    if (c.from == pos && c.to == pos) out += c.insert.length;
  }
  return out;
}

enum _Toward { back, forward, nearer }

/// [offset] moved to a grapheme cluster boundary of its line. A long
/// line's chunks end on boundaries (TX6), so only the chunk holding the
/// offset is read.
int _snap(CodeDocument doc, int offset, _Toward toward) {
  final line = doc.lineAt(offset);
  final lineStart = doc.lineStart(line);
  var column = offset - lineStart;
  if (column == 0 || column >= doc.lineLength(line)) return offset;
  var chunkStart = lineStart;
  for (final chunk in doc.lineChunks(line)) {
    if (column > chunk.length) {
      column -= chunk.length;
      chunkStart += chunk.length;
      continue;
    }
    if (column == chunk.length) return offset;
    final cluster = CharacterRange.at(chunk, column, column);
    final back = cluster.stringBeforeLength;
    if (back == column) return offset;
    final forward = back + cluster.current.length;
    final pick = switch (toward) {
      _Toward.back => back,
      _Toward.forward => forward,
      _Toward.nearer => column - back <= forward - column ? back : forward,
    };
    return chunkStart + pick;
  }
  return offset;
}
