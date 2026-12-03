import 'package:sumi/src/change/change_set.dart';

/// The composed changes since a recent version, for results computed on an
/// older snapshot (A.11.3). Internal: `CodeModel` keeps one.
final class ChangeLog {
  /// A log keeping the last [keep] versions' changes.
  new({this.keep = 256});

  /// Versions kept.
  final int keep;

  /// Records [changes] taking the document from [version] - 1 to
  /// [version].
  void add(int version, ChangeSet changes) => throw UnimplementedError();

  /// Changes from [version] to the latest (empty when [version] is the
  /// latest); null when [version] is older than kept.
  ChangeSet? since(int version) => throw UnimplementedError();
}
