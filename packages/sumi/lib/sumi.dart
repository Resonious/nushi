/// sumi, the code view and editor: the widget layer (Part B) over the
/// pure-Dart core, which it re-exports. Part B's public names are the
/// `show` lists below (PK5); everything else in `src/` is internal.
library;

export 'core.dart';
export 'src/input/code_text_keys.dart' show CodeKey, CodeTextKeys;
export 'src/widget/code_place.dart' show CodePlace, Revealed;
export 'src/widget/code_text.dart'
    show CodeScrollbarBuilder, CodeText, CodeTextScope;
export 'src/widget/controller.dart' show CodeTextController;
export 'src/widget/host.dart'
    show
        CodeMark,
        CodeTap,
        GutterColumn,
        GutterMetrics,
        GutterRow,
        GutterSide,
        MarkRole,
        MarkSink,
        MarkSource;
export 'src/widget/stats.dart' show CodeTextStats;
export 'src/widget/theme.dart' show CodeTextTheme, InkOnFill, SpanStyle;
