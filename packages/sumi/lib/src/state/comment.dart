import 'dart:math';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/fold/profiles.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';

/// Toggles line comments on the lines the selection covers (A-D18): when
/// every non-blank covered line starts (after its indent) with the
/// profile's line comment token, removes it and one following space; else
/// inserts the token and a space at the smallest indent of those lines.
/// Blank lines are untouched. A profile with no line comment wraps each
/// line in its block comment pair; with neither, null. Event `comment`,
/// one undo step.
///
/// The covered lines are `indentLines`' (a last line the selection reaches
/// only at column 0 is left out). Wrapping puts `open ` at the same
/// smallest indent and ` close` at each line's end; a line counts as
/// wrapped when it starts (after its indent) with the open token and ends
/// with the close token, and unwrapping removes them with one space inside
/// each. Null too when every covered line is blank. The selection is
/// mapped through the change (A.3.3); a caret at an inserted token goes
/// after it.
Transaction? toggleLineComment(CodeState s, LanguageProfile profile) {
  final block = profile.blockComment;
  final open = profile.lineComment ?? block?.open;
  if (open == null) return null;
  final close = profile.lineComment == null ? block?.close : null;
  final doc = s.doc;
  final (first, last) = coveredLines(doc, s.selection.primary.range);
  final lines = <({int start, int indent, int end})>[];
  for (var line = first; line <= last; line++) {
    final indent = leadingWhitespace(doc, line);
    final length = doc.lineLength(line);
    if (indent == length) continue;
    final start = doc.lineStart(line);
    lines.add((start: start, indent: start + indent, end: start + length));
  }
  if (lines.isEmpty) return null;

  bool has(int from, String token) =>
      from >= 0 &&
      from + token.length <= doc.length &&
      doc.slice(from, from + token.length) == token;
  bool wrapped(({int start, int indent, int end}) l) =>
      has(l.indent, open) &&
      (close == null ||
          l.end - l.indent >= open.length + close.length &&
              has(l.end - close.length, close));

  final changes = <Change>[];
  if (lines.every(wrapped)) {
    for (final l in lines) {
      final from = l.indent;
      var to = from + open.length;
      if (to < l.end && has(to, ' ')) to++;
      if (close == null) {
        changes.add(Change(from, to, ''));
        continue;
      }
      var tailFrom = l.end - close.length;
      if (tailFrom > to && has(tailFrom - 1, ' ')) tailFrom--;
      changes
        ..add(Change(from, to, ''))
        ..add(Change(max(tailFrom, to), l.end, ''));
    }
  } else {
    final indent = lines.map((l) => l.indent - l.start).reduce(min);
    for (final l in lines) {
      final at = l.start + indent;
      changes.add(Change(at, at, '$open '));
      if (close != null) changes.add(Change(l.end, l.end, ' $close'));
    }
  }
  final set = ChangeSet(changes, doc.length);
  final caret = s.selection.primary;
  return s.update(
    changes: set,
    // A caret where the token goes lands after it, as a text field's
    // insertion leaves it (B.9.3's ⌘/ row).
    selection: caret.isEmpty
        ? CodeSelection.caret(set.mapPos(caret.head, assoc: Assoc.after))
        : null,
    event: EditEvent.comment,
    scrollIntoView: true,
  );
}
