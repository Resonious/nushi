/// Streaming markdown for Flutter.
library;

export 'src/blocks.dart' show CodeLines;
export 'src/copy/join.dart';
export 'src/copy/markers.dart';
export 'src/copy/selected.dart'
    show CopyLog, copyParses, holdsSelection, selectedMarkdown;
export 'src/copy/write.dart' show markdownOfShown, markdownWords;
export 'src/fence.dart'
    show closesFence, fenceFor, longestFenceRun, openingFence;
export 'src/heal.dart' show heal, openMark;
export 'src/nested_fences.dart'
    show WidenedFence, shifted, widen, widenedFences;
export 'src/stream_marks.dart' show FreshRun;
export 'src/streaming_markdown.dart';
export 'src/text_marks.dart';
