import 'package:meta/meta.dart';
import 'package:sumi/src/fold/fold_range.dart';

/// A folded block as kept in the state: its range and the hashes that find
/// it again (A.8.6).
@immutable
final class FoldedBlock {
  /// The block.
  const new(
    this.header,
    this.lastHidden,
    this.kind,
    this.headHash,
    this.bodyHash,
  );

  /// The header line.
  final int header;

  /// The last hidden line.
  final int lastHidden;

  /// The range's kind.
  final FoldKind kind;

  /// FNV-1a 32 of the trimmed header line's UTF-16 units.
  final int headHash;

  /// FNV-1a 32 of the first non-blank hidden line, trimmed; 0 when none.
  final int bodyHash;

  @override
  bool operator ==(Object other) =>
      other is FoldedBlock &&
      other.header == header &&
      other.lastHidden == lastHidden &&
      other.kind == kind &&
      other.headHash == headHash &&
      other.bodyHash == bodyHash;

  @override
  int get hashCode => Object.hash(header, lastHidden, kind, headHash, bodyHash);

  @override
  String toString() => 'FoldedBlock($header→$lastHidden)';
}
