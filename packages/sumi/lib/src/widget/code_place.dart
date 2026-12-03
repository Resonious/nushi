import 'package:meta/meta.dart';

/// Where a view of a text stands: its top line and its caret (B.12.2),
/// the place a host keeps across a relaunch.
@immutable
final class CodePlace {
  /// A place; every field from 0.
  const new({this.topLine = 0, this.line = 0, this.column = 0});

  /// The line at the top of the view.
  final int topLine;

  /// The caret's line.
  final int line;

  /// The caret's column in UTF-16 units.
  final int column;

  @override
  bool operator ==(Object other) =>
      other is CodePlace &&
      other.topLine == topLine &&
      other.line == line &&
      other.column == column;

  @override
  int get hashCode => Object.hash(topLine, line, column);

  @override
  String toString() => 'CodePlace(top $topLine, caret $line:$column)';
}

/// What a `reveal` did (B.5.3).
enum Revealed {
  /// The range is in view, or will be after the next layout.
  shown,

  /// The range sits at scroll 0 under the host's `clearOf`: the host adds
  /// top padding, and the anchored line stays still while it does.
  needsRoom,
}
