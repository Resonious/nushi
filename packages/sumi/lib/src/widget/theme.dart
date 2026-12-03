import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Everything `CodeText` draws with that is not the text (B.11). Equal
/// when every field is equal, so a theme rebuilt from the same values in a
/// host's `build` keeps every cache; a change re-lays out the rows in view
/// only.
///
/// The package's defaults carry no colour: every colour is required or
/// nullable, and the host builds the theme from its own tokens. [text] is
/// used unmerged with `DefaultTextStyle` and never gets `letterSpacing`
/// (decision 10).
@immutable
final class CodeTextTheme {
  /// A theme. [text] must carry `fontSize` and `height`, from which the row
  /// height comes (B.2.1); the constructor asserts it, which is why it is
  /// not `const`. [selectionUnfocused] defaults to [selection].
  new({
    required this.text,
    required this.background,
    required this.spanStyles,
    required this.lineNumber,
    required this.caretLineNumber,
    required this.caret,
    required this.selection,
    required this.hit,
    required this.current,
    required this.currentEdge,
    required this.whitespace,
    required this.special,
    required this.specialFill,
    required this.indentGuide,
    required this.foldChevron,
    required this.foldChevronFolded,
    required this.foldChip,
    required this.foldChipText,
    required this.foldHover,
    this.caretWidth = 1.5,
    this.caretBlink = const Duration(milliseconds: 500),
    Color? selectionUnfocused,
    this.currentLine,
    this.markRadius = 3,
    this.markInflate = 1,
    this.composing,
    this.composingWidth = 1,
    this.composingClauseWidth = 2,
    this.foldChipRadius = 4,
    this.numberGap = 14,
    this.foldColumn = 12,
    this.locale = const Locale('ja'),
    this.inkOnFill = InkOnFill.asPublished,
  }) : assert(
         text.fontSize != null && text.height != null,
         'CodeTextTheme.text needs fontSize and height (B.2.1)',
       ),
       selectionUnfocused = selectionUnfocused ?? selection;

  /// The code's style: family, fallback chain, size, height, font
  /// features (ligatures off) and ink.
  final TextStyle text;

  /// Behind the text and the gutter.
  final Color background;

  /// The look of each style id (the host's capture index); an id past the
  /// list draws plain.
  final List<SpanStyle> spanStyles;

  /// Line numbers.
  final TextStyle lineNumber;

  /// The caret line's number.
  final Color caretLineNumber;

  /// The caret.
  final Color caret;

  /// The caret's width.
  final double caretWidth;

  /// Each half of the caret's blink.
  final Duration caretBlink;

  /// The selection while the view has focus.
  final Color selection;

  /// The selection while it has not.
  final Color selectionUnfocused;

  /// A band behind the caret's line; null draws none.
  final Color? currentLine;

  /// A find hit's fill.
  final Color hit;

  /// The current match's fill.
  final Color current;

  /// The current match's 1 px edge.
  final Color currentEdge;

  /// Corner radius of mark fills.
  final double markRadius;

  /// How far mark fills reach past their glyphs.
  final double markInflate;

  /// Whitespace marks.
  final Color whitespace;

  /// Special marks' outline and bar (B.2.5): a warning ink.
  final Color special;

  /// Special marks' box fill.
  final Color specialFill;

  /// Indent guides.
  final Color indentGuide;

  /// The composing underline; null: the run's own ink.
  final Color? composing;

  /// The composing underline's width.
  final double composingWidth;

  /// The width under the input method's selected clause.
  final double composingClauseWidth;

  /// A chevron that can fold.
  final Color foldChevron;

  /// A folded chevron.
  final Color foldChevronFolded;

  /// The fold chip's fill.
  final Color foldChip;

  /// The fold chip's `…`.
  final Color foldChipText;

  /// The fold chip's corner radius.
  final double foldChipRadius;

  /// The tint over a hovered chevron's rows.
  final Color foldHover;

  /// The least width of the columns after the numbers (ADR 0131), so code
  /// starts at the same x with or without marks.
  final double numberGap;

  /// The fold column's width, reserved for every file (B.4.1).
  final double foldColumn;

  /// The locale of every paragraph and run (B.2.3); Japanese glyph forms
  /// by default.
  final Locale locale;

  /// Code's ink on the fills the package paints (B.3.3).
  final InkOnFill inkOnFill;

  @override
  bool operator ==(Object other) =>
      other is CodeTextTheme &&
      other.text == text &&
      other.background == background &&
      listEquals(other.spanStyles, spanStyles) &&
      other.lineNumber == lineNumber &&
      other.caretLineNumber == caretLineNumber &&
      other.caret == caret &&
      other.caretWidth == caretWidth &&
      other.caretBlink == caretBlink &&
      other.selection == selection &&
      other.selectionUnfocused == selectionUnfocused &&
      other.currentLine == currentLine &&
      other.hit == hit &&
      other.current == current &&
      other.currentEdge == currentEdge &&
      other.markRadius == markRadius &&
      other.markInflate == markInflate &&
      other.whitespace == whitespace &&
      other.special == special &&
      other.specialFill == specialFill &&
      other.indentGuide == indentGuide &&
      other.composing == composing &&
      other.composingWidth == composingWidth &&
      other.composingClauseWidth == composingClauseWidth &&
      other.foldChevron == foldChevron &&
      other.foldChevronFolded == foldChevronFolded &&
      other.foldChip == foldChip &&
      other.foldChipText == foldChipText &&
      other.foldChipRadius == foldChipRadius &&
      other.foldHover == foldHover &&
      other.numberGap == numberGap &&
      other.foldColumn == foldColumn &&
      other.locale == locale &&
      other.inkOnFill == inkOnFill;

  @override
  int get hashCode => Object.hashAll([
    text,
    background,
    Object.hashAll(spanStyles),
    lineNumber,
    caretLineNumber,
    caret,
    caretWidth,
    caretBlink,
    selection,
    selectionUnfocused,
    currentLine,
    hit,
    current,
    currentEdge,
    markRadius,
    markInflate,
    whitespace,
    special,
    specialFill,
    indentGuide,
    composing,
    composingWidth,
    composingClauseWidth,
    foldChevron,
    foldChevronFolded,
    foldChip,
    foldChipText,
    foldChipRadius,
    foldHover,
    numberGap,
    foldColumn,
    locale,
    inkOnFill,
  ]);
}

/// A span's look: colour and face only, so a style never moves a row.
@immutable
final class SpanStyle {
  /// A style of [color].
  const new(this.color, {this.italic = false, this.bold = false});

  /// The ink.
  final Color color;

  /// Whether the face is italic.
  final bool italic;

  /// Whether the face is bold.
  final bool bold;

  @override
  bool operator ==(Object other) =>
      other is SpanStyle &&
      other.color == color &&
      other.italic == italic &&
      other.bold == bold;

  @override
  int get hashCode => Object.hash(color, italic, bold);
}

/// Code's ink on a fill the package paints (hits, the current match, the
/// selection). An object, not a closure, so a rebuilt theme compares equal
/// and caches survive; implementations compare by value or are constants.
abstract interface class InkOnFill {
  /// [ink] as drawn on the opaque [fill]; [ink] itself when it reads.
  Color inkOn(Color ink, Color fill);

  /// Every ink as published: the fill never changes it.
  static const InkOnFill asPublished = _AsPublished();
}

final class _AsPublished implements InkOnFill {
  const new();

  @override
  Color inkOn(Color ink, Color fill) => ink;
}
