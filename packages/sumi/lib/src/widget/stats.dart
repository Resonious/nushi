// The reset reaches the other test-only switches it resets (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:meta/meta.dart';
import 'package:sumi/src/input/kill_buffer.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/widget/code_text.dart';

/// Work counters of the widget layer for cost tests (B.15), as `CoreStats`
/// counts the core's: static `int`s bumped on paths the work already
/// takes, compared with counted bounds, never times (decision 15). The
/// row-index and highlight counters are `CoreStats`'.
@visibleForTesting
abstract final class CodeTextStats {
  /// Lines (or long-line chunks) laid out into a paragraph.
  static int linesShaped = 0;

  /// UTF-16 units handed to paragraph builders.
  static int unitsShaped = 0;

  /// Plain paragraphs built (number digits included).
  static int paragraphsBuilt = 0;

  /// Ink paragraphs built for code on a fill (B.3.3).
  static int inkParagraphsBuilt = 0;

  /// Layout passes of the render box, corrections included.
  static int layoutCycles = 0;

  /// Times the narrow and wide advances were measured (B.2.3).
  static int wideFactorMeasured = 0;

  /// Times the content picture was recorded (B.3.1).
  static int contentRecords = 0;

  /// Layout-cache entries moved or dropped by a document change.
  static int cacheRekeys = 0;

  /// The most UTF-16 units one `setEditingState` carried (S4).
  static int platformTextSent = 0;

  /// Input-method window resends after a stale delta (S4).
  static int imeResyncs = 0;

  /// Lines whose spans the view asked the scheduler for: each new hint's
  /// lines in view, overscan included (K15).
  static int spanLinesRequested = 0;

  /// Paragraph styles or runs built without the theme's locale (B-STRUT-4).
  static int localesMissing = 0;

  /// Sets every counter back to 0 and calls `CoreStats.reset()`; puts
  /// `CodeText.debugDeterministicCaret` back to false and empties the kill
  /// buffer. It does not touch the executor, and clears no layout cache
  /// (those are per render box).
  static void reset() {
    linesShaped = unitsShaped = paragraphsBuilt = inkParagraphsBuilt = 0;
    layoutCycles = wideFactorMeasured = contentRecords = cacheRekeys = 0;
    platformTextSent = imeResyncs = spanLinesRequested = localesMissing = 0;
    CoreStats.reset();
    CodeText.debugDeterministicCaret = false;
    KillBuffer.text = '';
  }
}
