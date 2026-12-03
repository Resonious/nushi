import 'package:sumi/src/highlight/syntax_engine.dart';

/// The spans layout draws with, as the UI holds them (B.7.2): the latest
/// `LineSpans` of each line, or of each chunk of a long line, and a span
/// version per line that moves whenever they change, so a layout-cache
/// entry built on older spans is rebuilt (B.2.7). Pure Dart; Part B's
/// highlight scheduler implements it.
abstract interface class SpanLookup {
  /// [line]'s spans for [chunk] (0 for a line that is not long), in UTF-16
  /// units of that piece's model text; null when none have landed.
  LineSpans? spansAt(int line, int chunk);

  /// [line]'s span version.
  int spanVersion(int line);
}
