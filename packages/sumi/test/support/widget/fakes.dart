import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:sumi/sumi.dart';

// Hosts and engines the widget tests share: invented stand-ins for the
// app's find marks, gutter columns and highlighter.

/// A highlighter whose every line is one span of [style], counting
/// nothing itself (the worker's counters do). Top-level factories below
/// build it, so a worker can call them.
final class OneSpanEngine implements SyntaxEngine {
  /// An engine colouring each line with style [style].
  const new({this.style = 1, this.wholePassLimit});

  /// The style id of every span.
  final int style;

  @override
  final int? wholePassLimit;

  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  List<LineSpans?> highlightLines(List<String> lines) => [
    for (final l in lines) _spans(l),
  ];

  LineSpans? _spans(String line) =>
      line.isEmpty ? null : Uint32List.fromList([0, line.length, style]);
}

/// Every line one span of style 1, no limit.
SyntaxEngine oneSpan(String language) => const OneSpanEngine();

/// Every line one span of style 99, past any theme's list.
SyntaxEngine unknownStyle(String language) => const OneSpanEngine(style: 99);

/// Every line one span of style 1, whole passes up to 200,000 units.
SyntaxEngine limited(String language) =>
    const OneSpanEngine(wholePassLimit: 200000);

/// Find hits as the app's marks give them: [hits] per line, counting
/// `collect` calls and the columns asked for.
final class FakeMarks extends ChangeNotifier implements MarkSource {
  /// Marks of [hits] (line to its (start, end) columns), [current] the
  /// current match's line and start.
  new(this.hits, {this.current});

  /// The hits by line.
  Map<int, List<(int, int)>> hits;

  /// The current match, if any.
  (int, int)? current;

  /// Every `collect` call, as (line, from, to).
  final List<(int, int, int)> asked = [];

  /// `addListener` calls: how often a view subscribed.
  int subscribed = 0;

  @override
  void addListener(VoidCallback listener) {
    subscribed++;
    super.addListener(listener);
  }

  /// Tells the view the marks changed.
  void changed() => notifyListeners();

  @override
  void collect(int line, int from, int to, MarkSink sink) {
    asked.add((line, from, to));
    for (final (start, end) in hits[line] ?? const <(int, int)>[]) {
      if (end < from || start > to) continue;
      final isCurrent = current == (line, start);
      sink.add(
        CodeMark(start, end, isCurrent ? MarkRole.current : MarkRole.hit),
      );
    }
  }

  @override
  bool anyIn(int firstLine, int lastLine, MarkRole role) {
    for (var l = firstLine; l <= lastLine; l++) {
      if (hits.containsKey(l)) return true;
    }
    return false;
  }
}

/// A host column of a fixed [width] on [side], counting `widthFor` and
/// `paint` calls and giving an overlay per row when [overlays].
final class FakeColumn extends ChangeNotifier with GutterColumn {
  /// A column [width] wide.
  new({this.width = 14, this.side = GutterSide.after, this.overlays = false});

  /// Its width; change it, then [changed].
  double width;

  @override
  final GutterSide side;

  /// Whether each row gets an overlay.
  final bool overlays;

  /// `widthFor` calls.
  int widthAsked = 0;

  /// The rows of each `paint` call.
  final List<List<GutterRow>> painted = [];

  /// `addListener` calls: how often a view subscribed.
  int subscribed = 0;

  @override
  void addListener(VoidCallback listener) {
    subscribed++;
    super.addListener(listener);
  }

  /// Tells the view the column changed.
  void changed() => notifyListeners();

  @override
  double widthFor(GutterMetrics m) {
    widthAsked++;
    return width;
  }

  @override
  void paint(
    Canvas canvas,
    Rect column,
    List<GutterRow> rows,
    GutterMetrics m,
  ) => painted.add(rows);

  @override
  Widget? cellOverlay(BuildContext context, GutterRow row, Rect cell) =>
      overlays ? SizedBox(key: ValueKey(('cell', row.line))) : null;
}

/// Code that does not read on [fills] (the hit, current and selection
/// fills of the test theme's): every ink on one of them turns to a fixed
/// contrasting colour, so each line drawn on such a fill builds its own
/// ink paragraph (B.3.3), as the app's published themes do.
@immutable
final class ContrastInk implements InkOnFill {
  /// Ink changed on [fills].
  const new(this.fills);

  /// The fills the ink changes on.
  final Set<Color> fills;

  /// The contrasting ink.
  static const Color ink = Color(0xFF000000);

  @override
  Color inkOn(Color ink, Color fill) =>
      fills.contains(fill) ? ContrastInk.ink : ink;

  @override
  bool operator ==(Object other) =>
      other is ContrastInk &&
      other.fills.length == fills.length &&
      other.fills.containsAll(fills);

  @override
  int get hashCode => Object.hashAllUnordered(fills);
}
