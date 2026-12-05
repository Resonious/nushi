/// The pure-Dart core of sumi: the document, its changes and history,
/// folds, rows, words and the background worker, with no Flutter import,
/// so it compiles for the web (A.1.1). Everything it offers is named in
/// the `show` lists below, and nothing else is exported: the internal
/// types (`DocWorker`, `DocJob`, `DocSettings`, the worker messages,
/// `ChangeLog`, `LineTable`, `RowIndex`, `LongLineRows`, `WrapMetrics`,
/// `HighlightJob`, `SlicedExecutor`, `IsolateExecutor`) stay in `src/`.
library;

export 'src/change/change_set.dart' show Assoc, Change, ChangeSet;
export 'src/change/splices.dart' show LineSplice, LineSplices;
export 'src/display/line_display.dart' show LineDisplay, SpecialKind;
export 'src/fold/fold_range.dart' show FoldKind, FoldRange, FoldRanges;
export 'src/fold/fold_source.dart' show FoldSource;
export 'src/fold/fold_state.dart' show FoldState, FoldedBlock;
export 'src/fold/kept_fold.dart' show KeptFold;
export 'src/fold/profiles.dart' show LanguageProfile;
export 'src/highlight/syntax_engine.dart'
    show LineSpans, LineTokenizer, SyntaxEngine, SyntaxFactory;
export 'src/log/code_log.dart' show CodeLog, CodeLogLevel, CodeLogLine;
export 'src/state/commands.dart'
    show
        Command,
        Unit,
        deleteBy,
        deleteToLineEdge,
        indentLines,
        insertNewlineAndIndent,
        insertText,
        killToLineEnd,
        moveBy,
        moveLines,
        openLine,
        outdentLines,
        selectAll,
        selectLineAt,
        selectWordAt,
        transpose,
        yank;
export 'src/state/comment.dart' show toggleLineComment;
export 'src/state/history.dart' show ExternalHistory, History;
export 'src/state/indent.dart' show IndentUnit;
export 'src/state/model.dart'
    show CodeModel, CodeModelOptions, CodeUpdate, LineEdit;
export 'src/state/selection.dart' show CaretBias, CodeSelection, SelectionRange;
export 'src/state/state.dart' show CodeState, EditEvent, Transaction;
export 'src/text/document.dart' show CodeDocument;
export 'src/text/line_ending.dart' show LineEnding;
export 'src/text/line_reader.dart' show LineReader;
export 'src/text/pos.dart' show CodePos, CodeRange;
export 'src/unicode/fnv.dart' show fnv1a32, fnv1a32Units;
export 'src/unicode/width.dart' show cellsOf;
export 'src/words/script_words.dart' show ScriptWords;
export 'src/words/word_breaker.dart' show WordBreaker;
export 'src/work/executor.dart' show Executor, Worker, WorkerHandle;
export 'src/work/platform_executor.dart'
    show debugDefaultExecutor, platformExecutor;
export 'src/work/sync_executor.dart' show SyncExecutor;
