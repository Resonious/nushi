import 'package:sumi/core.dart';
import 'package:sumi/src/fold/scan.dart';

/// Generated Go-like text of [f] folds, each hiding one line: three lines
/// a fold, so `foldBlocks(100000)` is 300,000 lines.
String foldBlocks(int f) =>
    [for (var i = 0; i < f; i++) 'block$i {\n\tvalue := $i\n}'].join('\n');

/// The Go profile's fold ranges of [doc], scanned once.
FoldRanges scanGo(CodeDocument doc) {
  final s = FoldScan(doc, LanguageProfile.forLanguage('go'), tabSize: 4).run();
  return FoldRanges.fromArrays(0, s.headers, s.lastHidden, s.kinds);
}
