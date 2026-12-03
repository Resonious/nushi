import 'package:meta/meta.dart';

import 'package:sumi/src/text/document.dart';

/// Sequential line access to one immutable snapshot: amortized O(1) per
/// line when lines are read in order or near each other, since it keeps the
/// current leaf (A.12). The find hook: the app's `DocHaystack` reads
/// through one.
final class LineReader {
  /// A reader of [doc]; hosts get one from [CodeDocument.lineReader].
  @internal
  new(this.doc);

  /// The snapshot read; an edit never changes it.
  final CodeDocument doc;

  /// Lines of [doc].
  int get lineCount => doc.lineCount;

  /// Line [line]'s text; a long line is joined once and kept until another
  /// line is read. Leaves entered are counted (CoreStats.leafVisits).
  String textOf(int line) => throw UnimplementedError();
}
