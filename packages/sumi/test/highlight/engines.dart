import 'dart:typed_data';

import 'package:sumi/sumi.dart';

// Engines that record what the worker hands them (B-HL tests): every
// call's line count and units, in order. Top-level, so a worker on the
// same isolate (SyncExecutor, SlicedExecutor) writes where the test reads.

/// Each `highlightLines` call: (lines, units).
final List<(int, int)> engineCalls = [];

/// One span of style 1 over each line, recording the call.
final class RecordingEngine implements SyntaxEngine {
  /// An engine with [wholePassLimit].
  const new({this.wholePassLimit});

  @override
  final int? wholePassLimit;

  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  List<LineSpans?> highlightLines(List<String> lines) {
    var units = 0;
    for (final l in lines) {
      units += l.length;
    }
    engineCalls.add((lines.length, units));
    return [
      for (final l in lines)
        if (l.isEmpty) null else Uint32List.fromList([0, l.length, 1]),
    ];
  }
}

/// Recording, no limit.
SyntaxEngine recording(String language) => const RecordingEngine();

/// Recording, whole passes up to 200,000 units (the app's until O29).
SyntaxEngine recordingLimited(String language) =>
    const RecordingEngine(wholePassLimit: 200000);
