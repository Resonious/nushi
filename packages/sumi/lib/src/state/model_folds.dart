import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/fold_state.dart';
import 'package:sumi/src/text/document.dart';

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
/// the innermost folded block hiding it (B.8.3); null when none, so a
/// press never opens a fold away from the line. O(log F).
int? unfoldTarget(FoldState folds, int line) {
  if (folds.at(line) != null) return line;
  return folds.innermostHiding(line)?.header;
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

/// The folded headers an own edit of [changes] on [doc] would add a line
/// under (A.8.5, B-D9): a text change inserting a break whose replaced
/// range ends on a folded header's line after its start, so the line it
/// makes would land inside the hidden range unseen. Each opens before the
/// edit applies. O(inserted units + log n + log F) a change.
Iterable<int> headersUnderBreaks(
  FoldState folds,
  CodeDocument doc,
  ChangeSet changes,
) sync* {
  for (final c in changes.textChanges) {
    if (!c.insert.contains('\n')) continue;
    final line = doc.lineAt(c.to);
    if (c.to > doc.lineStart(line) && folds.at(line) != null) yield line;
  }
}
