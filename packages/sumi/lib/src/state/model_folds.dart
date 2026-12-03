import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/fold_state.dart';

/// The range `CodeModel.fold` folds for [line]: the innermost range of
/// [ranges] holding it that [folds] has not folded yet, going out one
/// range at a time; null when every range holding it is folded.
FoldRange? foldTarget(FoldRanges ranges, FoldState folds, int line) {
  var r = ranges.innermostHolding(line);
  while (r != null && folds.at(r.header) != null) {
    final inner = r;
    var out = _before(ranges, inner.header);
    // Ranges nest or are disjoint: one holding the line above the header
    // either holds the whole range or ends above it.
    while (out != null && out.lastHidden < inner.header) {
      out = _before(ranges, out.header);
    }
    r = out;
  }
  return r;
}

FoldRange? _before(FoldRanges ranges, int header) =>
    header > 0 ? ranges.innermostHolding(header - 1) : null;

/// The header `CodeModel.unfold` opens for [line]: its own fold's, else
/// the innermost folded block hiding it, else, going in one fold at a time
/// as `fold` goes out, the first folded block inside the innermost range
/// of [ranges] holding [line] (its outermost one there); null when none.
/// O(log F + log Rf).
int? unfoldTarget(FoldRanges ranges, FoldState folds, int line) {
  if (folds.at(line) != null) return line;
  final hiding = folds.innermostHiding(line)?.header;
  if (hiding != null) return hiding;
  final range = ranges.innermostHolding(line);
  if (range == null) return null;
  final inside = folds.firstAfter(range.header);
  return inside != null && inside.header <= range.lastHidden
      ? inside.header
      : null;
}

/// Whether [a] and [b] fold the same blocks and hold the same pending
/// folds.
bool sameFolds(FoldState a, FoldState b) =>
    identical(a, b) ||
    (_same(a.blocks.toList(), b.blocks.toList()) &&
        _same(a.pending, b.pending));

bool _same(List<Object> a, List<Object> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
