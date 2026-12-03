// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:characters/characters.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/line_move.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/unicode/compose.dart';
import 'package:sumi/src/words/script_words.dart';
import 'package:sumi/src/words/word_breaker.dart';

/// A command: a transaction from a state, or null when it does nothing
/// (A.13.1). Every command's transaction is one undo step by A.7.1's
/// family rules, has `scrollIntoView: true`, and is refused by `CodeModel`
/// when read-only.
typedef Command = Transaction? Function(CodeState state);

/// Units moves and deletes go by.
enum Unit {
  /// One grapheme cluster.
  grapheme,

  /// One code point of a decomposed cluster (⌃⌫).
  component,

  /// A word run (A.10).
  word,

  /// To the logical line's start or end.
  line,

  /// To the document's start or end.
  document,
}

/// Replaces the selection with [text] (its `\r\n`, lone `\r` and `\n` each
/// one break with the dominant ending, A.5); the caret after it.
Transaction insertText(
  CodeState s,
  String text, {
  EditEvent event = EditEvent.type,
}) {
  final r = s.selection.primary;
  final insert = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  return s.update(
    changes: ChangeSet([Change(r.start, r.end, insert)], s.doc.length),
    selection: CodeSelection.caret(r.start + insert.length),
    event: event,
    scrollIntoView: true,
  );
}

/// Deletes the selection, or one [unit] back or [forward]. By grapheme it
/// removes a whole cluster either way; backward with
/// `indent: IndentUnit.spaces(n)` and only spaces before the caret on its
/// line, it deletes back to the previous multiple of n columns. By
/// component (⌃⌫): canonically decomposes the previous cluster, drops its
/// last code point and recomposes the rest (a cluster with nothing to
/// decompose goes whole). Events `deleteBack`, `deleteForward`,
/// `deleteWord` or `deleteLine` by unit. Null when nothing is deleted.
///
/// At a line's edge every unit but [Unit.document] deletes the break; a
/// line or document delete is a `deleteLine`, a forward component delete
/// is a grapheme one.
Transaction? deleteBy(
  CodeState s,
  Unit unit, {
  required bool forward,
  WordBreaker words = const ScriptWords(),
  IndentUnit? indent,
}) {
  final doc = s.doc;
  final r = s.selection.primary;
  final event = switch (unit) {
    Unit.grapheme ||
    Unit.component => forward ? EditEvent.deleteForward : EditEvent.deleteBack,
    Unit.word => EditEvent.deleteWord,
    Unit.line || Unit.document => EditEvent.deleteLine,
  };
  if (!r.isEmpty) return _replace(s, r.start, r.end, '', event);
  final head = r.head;
  final pos = doc.posAt(head);
  if (!forward && pos.column > 0) {
    if (unit == Unit.component) {
      final p = _Piece.of(doc, pos.line, pos.column);
      final from = p.clusterBack(head);
      final rest = withoutLastComponent(doc.slice(from, head)) ?? '';
      return _replace(s, from, head, rest, event);
    }
    if (unit == Unit.grapheme &&
        indent != null &&
        !indent.tabs &&
        indent.width > 0 &&
        leadingWhitespace(doc, pos.line, spacesOnly: true) >= pos.column) {
      final column = (pos.column - 1) ~/ indent.width * indent.width;
      return _replace(s, head - pos.column + column, head, '', event);
    }
  }
  var target = _stop(doc, head, unit, forward: forward, words: words);
  if (target == head && unit != Unit.document) {
    target = _stop(doc, head, Unit.grapheme, forward: forward, words: words);
  }
  if (target == head) return null;
  return forward
      ? _replace(s, head, target, '', event)
      : _replace(s, target, head, '', event);
}

/// Moves the caret one [unit] back or [forward] (a line moves to the
/// logical line's start or end; visual rows are Part B's), extending the
/// selection when [extend]. A `select` transaction; null when nothing
/// moves. A long line is read by chunks, never joined.
///
/// Without [extend], a selection collapses to its start or end by
/// grapheme (and component), and moves on from there by the larger
/// units. A word move at a line's edge crosses the break.
Transaction? moveBy(
  CodeState s,
  Unit unit, {
  required bool forward,
  bool extend = false,
  WordBreaker words = const ScriptWords(),
}) {
  final r = s.selection.primary;
  final edge = forward ? r.end : r.start;
  final int target;
  if (!r.isEmpty && !extend) {
    target = unit == Unit.grapheme || unit == Unit.component
        ? edge
        : _stop(s.doc, edge, unit, forward: forward, words: words);
  } else {
    target = _stop(s.doc, r.head, unit, forward: forward, words: words);
  }
  return _select(
    s,
    extend ? SelectionRange(r.anchor, target) : SelectionRange.caret(target),
  );
}

/// Selects the whole document.
Transaction? selectAll(CodeState s) =>
    _select(s, SelectionRange(0, s.doc.length));

/// Selects the word or run at [offset] (a double-click).
Transaction? selectWordAt(
  CodeState s,
  int offset, {
  WordBreaker words = const ScriptWords(),
}) {
  final pos = s.doc.posAt(offset);
  final p = _Piece.of(s.doc, pos.line, pos.column);
  final word = words.wordAt(p.text, offset - p.start);
  return _select(s, SelectionRange(p.start + word.start, p.start + word.end));
}

/// Selects line [line] with its break (a triple-click).
Transaction? selectLineAt(CodeState s, int line) {
  final doc = s.doc;
  final end = line + 1 < doc.lineCount
      ? doc.lineStart(line + 1)
      : doc.lineEnd(line);
  return _select(s, SelectionRange(doc.lineStart(line), end));
}

/// Return (T5): the selection becomes a break; the new line starts with
/// the leading whitespace of the selection's first line cut at the caret;
/// between an adjacent opener and closer (`{}`, `()`, `[]`) one more unit
/// goes on a middle line, the closer on its own line at the old indent and
/// the caret after the extra unit. The break takes the split line's ending
/// (`dominantEnding` when it is `none`, A.5). No extra indent after a lone
/// opener (O2). Event `newline`; null while composing. [indent] is the
/// extra unit (T5's `insertNewlineAndIndent(state, unit)`; A.13.1's
/// signature names none).
///
/// The split line is the one the selection ends on, whose tail keeps its
/// ending, so both halves end alike.
Transaction? insertNewlineAndIndent(
  CodeState s, {
  required IndentUnit indent,
}) => newlineWithIndent(s, indent);

/// Tab (T3): a collapsed caret, or a selection inside one line that is not
/// the whole line, becomes one tab or [unit] with the caret after it;
/// otherwise each covered line gets one [unit] at its start, a last line
/// the selection reaches only at column 0 left out, and the selection's
/// offsets on those lines move with them. Event `type` for the one-caret
/// case, `indent` otherwise.
Transaction? indentLines(CodeState s, IndentUnit unit) => indentBy(s, unit);

/// ⇧Tab (T4): per covered line one leading tab, or else up to n spaces for
/// `IndentUnit.spaces(n)`, or up to [tabSize] spaces for
/// `IndentUnit.tabs()`; offsets move back, never below the line's start.
/// Event `outdent`; null when no line changes.
Transaction? outdentLines(
  CodeState s,
  IndentUnit unit, {
  required int tabSize,
}) => outdentBy(s, unit, tabSize);

/// ⌃T: swaps the graphemes around the caret (`api`, its own step).
///
/// At a line's end it swaps the two before the caret, as AppKit and
/// Flutter's `TransposeCharactersIntent` do; the caret goes after the
/// pair. Null with a selection, at a line's start, or on a line of fewer
/// than two clusters.
Transaction? transpose(CodeState s) {
  final r = s.selection.primary;
  if (!r.isEmpty) return null;
  final doc = s.doc;
  final pos = doc.posAt(r.head);
  if (pos.column == 0) return null;
  final p = _Piece.of(doc, pos.line, pos.column);
  final lineStart = r.head - pos.column;
  final atEnd = pos.column == doc.lineLength(pos.line);
  final middle = atEnd ? p.clusterBack(r.head) : r.head;
  if (atEnd && middle == lineStart) return null;
  final from = p.clusterBack(middle);
  final to = atEnd ? r.head : p.clusterForward(middle);
  final text = doc.slice(middle, to) + doc.slice(from, middle);
  return s.update(
    changes: ChangeSet([Change(from, to, text)], doc.length),
    selection: CodeSelection.caret(to),
    scrollIntoView: true,
  );
}

/// ⌃K: removes to the line's end, or the break when the caret is at the
/// end, and returns that text for the kill buffer (`deleteLine`).
///
/// A selection is removed and returned whole; null at the document's end.
({Transaction tr, String killed})? killToLineEnd(CodeState s) {
  final doc = s.doc;
  final r = s.selection.primary;
  var to = r.end;
  if (r.isEmpty) {
    final line = doc.posAt(r.head).line;
    to = doc.lineEnd(line);
    if (to == r.head) {
      if (line + 1 == doc.lineCount) return null;
      to++;
    }
  }
  final killed = doc.slice(r.start, to);
  final tr = _replace(s, r.start, to, '', EditEvent.deleteLine);
  return (tr: tr, killed: killed);
}

/// ⌃Y: inserts [killed] (`paste`, breaks per A.5). Null when [killed] is
/// empty.
Transaction? yank(CodeState s, String killed) =>
    killed.isEmpty ? null : insertText(s, killed, event: EditEvent.paste);

/// ⌃O: inserts a break after the caret with the split line's ending
/// (`dominantEnding` on the last line, A.5) and leaves the caret before it
/// (`newline`).
///
/// A selection is replaced by the break, as Return replaces it.
Transaction? openLine(CodeState s) {
  final doc = s.doc;
  final r = s.selection.primary;
  final ending = splitEnding(doc, doc.posAt(r.end).line);
  return s.update(
    changes: ChangeSet([
      Change(r.start, r.end, '\n', endings: [ending]),
    ], doc.length),
    selection: CodeSelection.caret(r.start),
    event: EditEvent.newline,
    scrollIntoView: true,
  );
}

/// Today's line move (P1): the lines the selection covers (a last line
/// it reaches only at column 0 left out) swap with the line above
/// ([up]) or below as one `moveLines` transaction; the selection moves
/// with them; null at the document's first (last) line. Each moved line
/// keeps its ending, except that the line which becomes the document's
/// last takes `none` and the one that stops being last takes
/// `dominantEnding` (A.5).
Transaction? moveLines(CodeState s, {required bool up}) =>
    moveLinesBy(s, up: up);

/// Today's line delete back and forward (P1): with a selection deletes
/// it; at the logical line's start (end) deletes one grapheme back
/// (forward), joining lines; else deletes from the caret to the logical
/// line's start (end), never only to a wrapped row's edge. A `deleteLine`
/// event; null at the document's start (end).
Transaction? deleteToLineEdge(CodeState s, {required bool forward}) =>
    deleteBy(s, Unit.line, forward: forward);

/// [from]..[to] become [insert], the caret after it.
Transaction _replace(
  CodeState s,
  int from,
  int to,
  String insert,
  EditEvent event,
) => s.update(
  changes: ChangeSet([Change(from, to, insert)], s.doc.length),
  selection: CodeSelection.caret(from + insert.length),
  event: event,
  scrollIntoView: true,
);

/// A `select` transaction to [range]; null when it is the selection now.
Transaction? _select(CodeState s, SelectionRange range) {
  final r = s.selection.primary;
  if (r.anchor == range.anchor && r.head == range.head) return null;
  return s.update(
    selection: CodeSelection.single(range),
    event: EditEvent.select,
    scrollIntoView: true,
  );
}

/// Where a move by [unit] from [offset] lands; [offset] itself at an edge
/// it cannot pass. A grapheme or word move at a line's edge crosses the
/// break; a line move stops at the line's edge.
int _stop(
  CodeDocument doc,
  int offset,
  Unit unit, {
  required bool forward,
  required WordBreaker words,
}) {
  if (unit == Unit.document) return forward ? doc.length : 0;
  final pos = doc.posAt(offset);
  final length = doc.lineLength(pos.line);
  if (unit == Unit.line) {
    return forward ? offset - pos.column + length : offset - pos.column;
  }
  if (forward && pos.column == length) {
    return pos.line + 1 < doc.lineCount ? offset + 1 : offset;
  }
  if (!forward && pos.column == 0) return pos.line > 0 ? offset - 1 : offset;
  final p = _Piece.of(doc, pos.line, pos.column);
  if (unit != Unit.word) {
    return forward ? p.clusterForward(offset) : p.clusterBack(offset);
  }
  final column = offset - p.start;
  final stop = forward
      ? words.nextStop(p.text, column) ?? p.text.length
      : words.previousStop(p.text, column) ?? 0;
  return p.start + stop;
}

/// The text a cluster or word step reads around a column (A.10): the whole
/// line, or for a long line the chunk holding the column with its
/// neighbours, never the joined line. Offsets in and out are the
/// document's.
final class _Piece {
  const new(this.text, this.start);

  /// The piece of [line] around [column]. Its units count in
  /// CoreStats.unitsScanned: what a word or cluster command may read (WB4).
  factory of(CodeDocument doc, int line, int column) {
    final lineStart = doc.lineStart(line);
    final chunks = doc.lineChunks(line);
    if (chunks.length == 1) {
      CoreStats.unitsScanned += chunks.single.length;
      return _Piece(chunks.single, lineStart);
    }
    var at = 0;
    var i = 0;
    while (i < chunks.length - 1 && column >= at + chunks[i].length) {
      at += chunks[i].length;
      i++;
    }
    final from = i > 0 ? i - 1 : i;
    final to = i < chunks.length - 1 ? i + 2 : i + 1;
    if (from < i) at -= chunks[from].length;
    final text = chunks.sublist(from, to).join();
    CoreStats.unitsScanned += text.length;
    return _Piece(text, lineStart + at);
  }

  /// The piece's text.
  final String text;

  /// The document offset of the piece's first unit.
  final int start;

  /// The start of the cluster ending at [offset].
  int clusterBack(int offset) {
    final range = CharacterRange.at(text, offset - start)..moveBack();
    return start + range.stringBeforeLength;
  }

  /// The end of the cluster starting at [offset].
  int clusterForward(int offset) {
    final range = CharacterRange.at(text, offset - start)..moveNext();
    return start + text.length - range.stringAfterLength;
  }
}
