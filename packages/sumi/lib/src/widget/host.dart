import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Where a host's gutter column sits (B.4.1).
enum GutterSide {
  /// Left of the line numbers (Blame).
  before,

  /// Right of the line numbers, before the fold column (change marks).
  after,
}

/// One line's cell in a host's gutter column, for the rows in view.
@immutable
final class GutterRow {
  /// A row of [line].
  const new({
    required this.line,
    required this.lastLine,
    required this.top,
    required this.height,
    required this.lineHeight,
    required this.hasCaret,
  });

  /// The line, from 0.
  final int line;

  /// [line] unless a folded header: then its last hidden line, so a marks
  /// column can show the strongest mark of the hidden lines.
  final int lastLine;

  /// The cell's top in the column's box.
  final double top;

  /// The height of all the line's rows.
  final double height;

  /// One row's height.
  final double lineHeight;

  /// Whether the caret is on the line.
  final bool hasCaret;

  @override
  bool operator ==(Object other) =>
      other is GutterRow &&
      other.line == line &&
      other.lastLine == lastLine &&
      other.top == top &&
      other.height == height &&
      other.lineHeight == lineHeight &&
      other.hasCaret == hasCaret;

  @override
  int get hashCode =>
      Object.hash(line, lastLine, top, height, lineHeight, hasCaret);
}

/// What a gutter column sizes and paints by.
@immutable
final class GutterMetrics {
  /// The metrics of one layout.
  const new({
    required this.lineHeight,
    required this.column,
    required this.textScaler,
    required this.viewportWidth,
    required this.lineCount,
  });

  /// One row's height.
  final double lineHeight;

  /// A digit's width in the code font.
  final double column;

  /// The text scaler the view lays out with.
  final TextScaler textScaler;

  /// The whole view's width.
  final double viewportWidth;

  /// The document's line count.
  final int lineCount;

  @override
  bool operator ==(Object other) =>
      other is GutterMetrics &&
      other.lineHeight == lineHeight &&
      other.column == column &&
      other.textScaler == textScaler &&
      other.viewportWidth == viewportWidth &&
      other.lineCount == lineCount;

  @override
  int get hashCode =>
      Object.hash(lineHeight, column, textScaler, viewportWidth, lineCount);
}

/// A column the host paints (change marks, Blame). Its width is the same
/// for every row, so the text never moves. A notification relays out once
/// (`widthFor` asked again) and re-records the content (B.3.1). A mixin
/// class, so a host that extends `ChangeNotifier` keeps [cellOverlay]'s
/// default.
abstract mixin class GutterColumn implements Listenable {
  /// Which side of the numbers it sits on.
  GutterSide get side;

  /// Its width under [m]; asked once a layout after a notification or a
  /// metrics change.
  double widthFor(GutterMetrics m);

  /// Paints every row in view at once inside [column] (the view's
  /// coordinates).
  void paint(Canvas canvas, Rect column, List<GutterRow> rows, GutterMetrics m);

  /// A widget over [row]'s cell for hover and press; built in layout for
  /// rows in view only, in the same frame as their paint (B-GUT-2).
  Widget? cellOverlay(BuildContext context, GutterRow row, Rect cell) => null;
}

/// What a range mark is (B.12.3).
enum MarkRole {
  /// A find hit: `CodeTextTheme.hit`.
  hit,

  /// The current match: `CodeTextTheme.current` with its edge.
  current,

  /// The host's own fill and edge.
  custom,
}

/// One range mark on one line.
@immutable
final class CodeMark {
  /// A mark of [role] over columns [start] to [end].
  const new(this.start, this.end, this.role, {this.fill, this.edge});

  /// First UTF-16 column in the line's model text.
  final int start;

  /// End column, exclusive.
  final int end;

  /// What it is.
  final MarkRole role;

  /// A custom mark's fill.
  final Color? fill;

  /// A custom mark's 1 px edge; null for none.
  final Color? edge;

  @override
  bool operator ==(Object other) =>
      other is CodeMark &&
      other.start == start &&
      other.end == end &&
      other.role == role &&
      other.fill == fill &&
      other.edge == edge;

  @override
  int get hashCode => Object.hash(start, end, role, fill, edge);
}

/// Takes the marks a [MarkSource] gives for one line.
abstract interface class MarkSink {
  /// Adds [mark].
  void add(CodeMark mark);
}

/// Range marks the host keeps (find). Asked at paint for rows in view; on
/// an unwrapped long line only for the columns in sight. A notification
/// re-records the content and the chip fills, with no layout and no
/// paragraph built (B.3.1).
abstract interface class MarkSource implements Listenable {
  /// Adds [line]'s marks that touch columns [from] to [to] to [sink].
  void collect(int line, int from, int to, MarkSink sink);

  /// Whether any mark of [role] lies in lines [firstLine] to [lastLine]
  /// (a fold chip's fill, S3).
  bool anyIn(int firstLine, int lastLine, MarkRole role);
}

/// Where a secondary press landed (B.9.5).
@immutable
final class CodeTap {
  /// A press at [global] on [line].
  const new({
    required this.global,
    required this.line,
    required this.column,
    required this.insideSelection,
    required this.inGutter,
    this.modifiers = const {},
  });

  /// The press in global coordinates (where the host opens its menu).
  final Offset global;

  /// The line, from 0.
  final int line;

  /// The UTF-16 column in the line; 0 in the gutter.
  final int column;

  /// Whether it landed inside the selection, which it then kept.
  final bool insideSelection;

  /// Whether it landed in the gutter (the caret did not move).
  final bool inGutter;

  /// The modifier keys held.
  final Set<LogicalKeyboardKey> modifiers;
}
