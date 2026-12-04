import 'package:meta/meta.dart';
import 'package:sumi/src/log/code_log.dart';

/// Work counters for cost tests, reset in each test's `setUp`.
///
/// Every counter is an `int` bumped on a path the work already takes; none
/// allocates. Cost tests compare them with counted bounds, never times
/// (decision 15). Not part of the published API: `package:sumi/testing.dart`
/// exports it, `package:sumi/core.dart` does not.
///
/// The highlight counters ([linesTokenized], [highlightUnits],
/// [engineBuilds], [wholePassesStarted], [spanLinesPosted]) are counted in
/// the worker's highlight job and, on the VM's isolate, summed into each
/// result and added on the UI side. Every other counter the worker bumps is
/// counted only where the worker runs, so a cost test reading one runs on a
/// `SyncExecutor`.
@visibleForTesting
abstract final class CoreStats {
  /// UTF-16 units read while building a document from raw text.
  static int unitsScanned = 0;

  /// UTF-16 units joined into a string longer than one stored line or chunk.
  static int unitsJoined = 0;

  /// UTF-16 units copied into new line or chunk strings by an edit.
  static int unitsCopied = 0;

  /// Tree entries (line entries and child references) copied by an edit.
  static int nodesCopied = 0;

  /// Leaves a walk or a reader entered.
  static int leafVisits = 0;

  /// Line pairs compared by `CodeModel.replaceAll`.
  static int linesCompared = 0;

  /// Writes to a row index's arrays and trees.
  static int indexWrites = 0;

  /// Reads of a row index's trees.
  static int indexReads = 0;

  /// Steps a row index's cursor took, one a line (the view's row walk).
  static int cursorSteps = 0;

  /// Row estimates computed from cells.
  static int rowsEstimated = 0;

  /// Writes to a side table (`LineTable`) by a splice.
  static int sideTableWrites = 0;

  /// UTF-16 units the fold scanner read.
  static int foldScanUnits = 0;

  /// Fold blocks built by Fold all or a scan.
  static int foldBlocksBuilt = 0;

  /// Fold blocks mapped through a splice.
  static int foldBlocksMapped = 0;

  /// Fold spans and tree slots that fold updates and lookups read or
  /// wrote (`FoldRanges`, `FoldState` and the row index's fold work): the
  /// work [foldBlocksMapped] counts in blocks, counted per entry.
  static int foldEntriesTouched = 0;

  /// Lines hashed while re-anchoring folds.
  static int linesHashed = 0;

  /// UTF-16 units read to count display cells.
  static int cellScanUnits = 0;

  /// Messages sent from the UI side to a worker.
  static int workerMessages = 0;

  /// UTF-16 units of text carried by those messages.
  static int workerUnitsSent = 0;

  /// Whole document texts sent to a worker.
  static int workerFullTexts = 0;

  /// Worker steps run.
  static int workerSteps = 0;

  /// The most units any one worker step spent.
  static int workerUnitsPerStepMax = 0;

  /// Lines a highlight engine tokenized.
  static int linesTokenized = 0;

  /// UTF-16 units handed to highlight engines.
  static int highlightUnits = 0;

  /// Highlight engines built.
  static int engineBuilds = 0;

  /// Whole-document highlight passes started.
  static int wholePassesStarted = 0;

  /// Lines whose spans a worker posted.
  static int spanLinesPosted = 0;

  /// Bytes the undo history keeps, as A.7.2 counts them.
  static int historyBytes = 0;

  /// History entries rebased over an external change.
  static int historyRebases = 0;

  /// A long line's chunks the span table looked at to remap an edit's
  /// spans (B-HL-12): the chunks the edit touched, never every chunk.
  static int spanChunksVisited = 0;

  /// Sets every counter back to 0 and the log (`CodeLog`) back to no sink,
  /// so no test sees a line another asked for. It does not touch the
  /// executor (`debugDefaultExecutor`), which each test's `setUp` sets
  /// fresh.
  static void reset() {
    // Marked for tests, as this class is.
    // ignore: invalid_use_of_visible_for_testing_member
    CodeLog.debugReset();
    unitsScanned = unitsJoined = unitsCopied = nodesCopied = 0;
    leafVisits = linesCompared = 0;
    indexWrites = indexReads = rowsEstimated = sideTableWrites = 0;
    cursorSteps = 0;
    foldScanUnits = foldBlocksBuilt = foldBlocksMapped = 0;
    foldEntriesTouched = 0;
    linesHashed = cellScanUnits = 0;
    workerMessages = workerUnitsSent = workerFullTexts = 0;
    workerSteps = workerUnitsPerStepMax = 0;
    linesTokenized = highlightUnits = engineBuilds = 0;
    wholePassesStarted = spanLinesPosted = 0;
    historyBytes = historyRebases = spanChunksVisited = 0;
  }
}
