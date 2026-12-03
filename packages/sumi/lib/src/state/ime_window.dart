import 'package:meta/meta.dart';

import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';

/// The text the IME and the semantics node see, at most `maxUnits` units
/// (A.4). Internal: Part B's input client and semantics read it.
@immutable
final class ImeWindow {
  /// A window starting at [start].
  const new({
    required this.start,
    required this.text,
    required this.selectionStart,
    required this.selectionEnd,
    required this.composingStart,
    required this.composingEnd,
  });

  /// Document offset of `text[0]`.
  final int start;

  /// Logical text (breaks as `\n`).
  final String text;

  /// Selection start in the window, clipped.
  final int selectionStart;

  /// Selection end in the window, clipped.
  final int selectionEnd;

  /// Composing start in the window; -1 when none.
  final int composingStart;

  /// Composing end in the window; -1 when none.
  final int composingEnd;

  @override
  bool operator ==(Object other) =>
      other is ImeWindow &&
      other.start == start &&
      other.text == text &&
      other.selectionStart == selectionStart &&
      other.selectionEnd == selectionEnd &&
      other.composingStart == composingStart &&
      other.composingEnd == composingEnd;

  @override
  int get hashCode => Object.hash(
    start,
    text,
    selectionStart,
    selectionEnd,
    composingStart,
    composingEnd,
  );
}

/// The window for [selection] in [doc] (decision 8, B.9.1's rule; frozen as
/// a signature pending S0's hand results, C.7.0): when the selection is not
/// collapsed and the lines it covers total at most [maxUnits], those lines;
/// else the caret line when it is at most [maxUnits]; else a [maxUnits]
/// slice around the caret (half before when possible), cut on grapheme
/// boundaries, always holding text before the caret. The selection is
/// clipped to the window; [composing] is mapped into it.
ImeWindow imeWindow(
  CodeDocument doc,
  CodeSelection selection,
  CodeRange? composing, {
  int maxUnits = 4096,
}) => throw UnimplementedError();
