import 'package:meta/meta.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/fold/fold_source.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/words/script_words.dart';
import 'package:sumi/src/words/word_breaker.dart';

/// A raw line-level edit from outside (a disk change), in the current
/// document's lines: lines [fromLine, toLine) become [rawLines], each with
/// its terminator (only a line that becomes the document's last may lack
/// one).
typedef LineEdit = ({int fromLine, int toLine, List<String> rawLines});

/// What one transaction, or one fold change, did, for listeners. A
/// fold-only update (a fold action, Fold all, or a scan's `check` that
/// opened or re-anchored folds) has empty changes, before == after and
/// [foldsChanged] true.
@immutable
final class CodeUpdate {
  /// Every field given; built by [CodeModel]. Internal.
  @internal
  const new({
    required this.before,
    required this.after,
    required this.changes,
    required this.splices,
    required this.event,
    required this.selectionChanged,
    required this.foldsChanged,
    this.scrollIntoView = false,
  });

  /// The state before.
  final CodeState before;

  /// The state after.
  final CodeState after;

  /// The document changes; empty for a selection or fold update.
  final ChangeSet changes;

  /// The changes' line splices on [before]'s document.
  final LineSplices splices;

  /// What made it.
  final EditEvent event;

  /// Whether the document changed.
  bool get docChanged => !changes.isEmpty;

  /// Whether the selection changed.
  final bool selectionChanged;

  /// Whether the folds changed.
  final bool foldsChanged;

  /// Whether the transaction asked the view to reveal the caret
  /// (`Transaction.scrollIntoView`: every command's does, B.5.3's caret
  /// reveal); false for a fold-only update.
  final bool scrollIntoView;

  /// `splices.firstLine`: where find re-searches and marks re-map from.
  int get firstLine => splices.firstLine;

  /// `after.version`.
  int get version => after.version;
}

/// Options fixed at creation.
@immutable
final class CodeModelOptions {
  /// The options; every one has a default.
  const new({
    this.readOnly = false,
    this.indent,
    this.tabSize = 4,
    this.language,
    this.syntax,
    this.words = const ScriptWords(),
    this.historyCapBytes = 32 << 20,
    this.foldSources = const [],
    this.folds = const [],
  });

  /// Whether the model starts read-only.
  final bool readOnly;

  /// The indent unit; null: `IndentUnit.detect(doc, tabSize:)` on the
  /// opening text and on each new base.
  final IndentUnit? indent;

  /// Tab stops in cells, at least 1 (`CodeModel` throws RangeError
  /// otherwise).
  final int tabSize;

  /// The app's language id (highlight.js keys), for profiles and
  /// highlighting.
  final String? language;

  /// Builds the highlight engine in the worker; null: no highlighting.
  final SyntaxFactory? syntax;

  /// Word edges for word moves and deletes.
  final WordBreaker words;

  /// The undo history's byte cap.
  final int historyCapBytes;

  /// Fold sources besides the built-in scanner.
  final List<FoldSource> foldSources;

  /// Kept folds to restore, held until the first scan lands
  /// ([CodeModel.restoreFolds]).
  final List<KeptFold> folds;
}
