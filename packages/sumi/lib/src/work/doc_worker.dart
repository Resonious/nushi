import 'package:meta/meta.dart';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/work/executor.dart';

/// Internal: a built-in job inside a [DocWorker], sharing its document
/// copy.
abstract interface class DocJob {
  /// The document arrived.
  void init(CodeDocument doc, int version, DocSettings settings);

  /// The document changed to [after] at [version].
  void changed(ChangeSet changes, CodeDocument after, int version);

  /// New settings.
  void settings(DocSettings settings);

  /// The lines in view.
  void hint(int firstLine, int lastLine);

  /// Units used (0 when idle); results through [post].
  int step(int budget, void Function(Object result) post);
}

/// A document's worker settings. [syntax] is a top-level or static
/// function, compared by identity: a new one rebuilds the highlight engine
/// in `settings()`, with no new DocInit.
@immutable
final class DocSettings {
  /// The settings.
  const new({this.tabSize = 4, this.language, this.syntax});

  /// Tab stops in cells.
  final int tabSize;

  /// The language id.
  final String? language;

  /// Builds the highlight engine; null: no highlighting.
  final SyntaxFactory? syntax;

  @override
  bool operator ==(Object other) =>
      other is DocSettings &&
      other.tabSize == tabSize &&
      other.language == language &&
      identical(other.syntax, syntax);

  @override
  int get hashCode => Object.hash(tabSize, language, syntax);
}

/// One worker per document (A.11.2), internal. Holds its own
/// `CodeDocument` built from the raw text once (`DocInit`), then kept in
/// step by `DocChange` messages. Runs three built-in jobs and no host job:
/// cells, the fold scan (on `DocScanNow` only) and highlighting
/// (`HighlightJob`). Each `step` gives the budget to the first job with
/// pending work, in this order: highlighting's view window, cells for the
/// hinted range, cells for the rest, the fold scan, highlighting's whole
/// pass. A job that throws is dropped for that document and the error is
/// rethrown to the executor once; the other jobs go on.
final class DocWorker implements Worker {
  /// A worker waiting for its `DocInit`.
  new();

  /// What `Executor.start` takes: a static function building one.
  static Worker create() => DocWorker();

  @override
  void receive(Object message) => throw UnimplementedError();

  @override
  bool step(int budget, void Function(Object result) post) =>
      throw UnimplementedError();

  /// The worker's own document copy (EX5).
  @visibleForTesting
  CodeDocument get debugDoc => throw UnimplementedError();
}
