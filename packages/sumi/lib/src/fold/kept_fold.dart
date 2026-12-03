import 'package:meta/meta.dart';

/// One fold as the app keeps it across a relaunch: `[header, lastHidden,
/// headHash, bodyHash]` (A.8.4, A.8.6). The hashes are `fnv1a32` of the
/// trimmed header line and of the first non-blank hidden line, trimmed (0
/// when none).
@immutable
final class KeptFold {
  /// The kept fold.
  const new(this.header, this.lastHidden, this.headHash, this.bodyHash);

  /// Reads `[header, lastHidden, headHash, bodyHash]`; throws
  /// FormatException on any other shape.
  factory fromJson(Object? json) {
    if (json
        case [
          final int header,
          final int lastHidden,
          final int headHash,
          final int bodyHash,
        ]
        when header >= 0 && lastHidden > header) {
      return KeptFold(header, lastHidden, headHash, bodyHash);
    }
    throw FormatException('not a kept fold: $json');
  }

  /// The header line when kept.
  final int header;

  /// The last hidden line when kept.
  final int lastHidden;

  /// FNV-1a 32 of the trimmed header line.
  final int headHash;

  /// FNV-1a 32 of the first non-blank hidden line, trimmed; 0 when none.
  final int bodyHash;

  /// `[header, lastHidden, headHash, bodyHash]`.
  List<int> toJson() => [header, lastHidden, headHash, bodyHash];

  @override
  bool operator ==(Object other) =>
      other is KeptFold &&
      other.header == header &&
      other.lastHidden == lastHidden &&
      other.headHash == headHash &&
      other.bodyHash == bodyHash;

  @override
  int get hashCode => Object.hash(header, lastHidden, headHash, bodyHash);

  @override
  String toString() => 'KeptFold($header, $lastHidden)';
}
