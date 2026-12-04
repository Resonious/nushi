// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:meta/meta.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/long_line.dart';
import 'package:sumi/src/text/tree.dart';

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

  TreeLeaf? _leaf;
  int _first = 0;
  int _joinedLine = -1;
  String _joined = '';

  /// Lines of [doc].
  int get lineCount => doc.lineCount;

  /// Line [line]'s text; a long line is joined once and kept until another
  /// line is read. Leaves entered are counted (CoreStats.leafVisits).
  String textOf(int line) {
    final entry = entryOf(line);
    if (entry is String) {
      _joinedLine = -1;
      _joined = '';
      return entry;
    }
    if (line != _joinedLine) {
      _joined = joinEntry(entry);
      _joinedLine = line;
    }
    return _joined;
  }

  /// Line [line] as stored, never joined: a `String`, or a `LongLine` of
  /// chunks for a line over `longLineUnits`. Leaves entered are counted
  /// (CoreStats.leafVisits).
  @internal
  Object entryOf(int line) {
    RangeError.checkValueInInterval(line, 0, lineCount - 1, 'line');
    var leaf = _leaf;
    if (leaf == null || line < _first || line >= _first + leaf.lineCount) {
      final at = findLine(doc.tree, line);
      _leaf = leaf = at.leaf;
      _first = at.firstLine;
      CoreStats.leafVisits++;
    }
    return leaf.entries[line - _first];
  }
}
