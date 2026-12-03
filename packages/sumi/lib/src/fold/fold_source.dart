import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/text/document.dart';

/// A source of fold ranges besides the built-in scanner (decision 6).
abstract interface class FoldSource {
  /// Ranges for [doc]; may complete later. Called at most once per version
  /// scanned. The model keeps [version] and maps a late result through
  /// `changesSince(version)?.splices(doc)`, dropping it when that is null,
  /// when this source was replaced meanwhile, or after dispose (A.13).
  Future<List<FoldRange>> rangesFor(CodeDocument doc, int version);
}
