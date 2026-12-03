/// sumi's pure test kit (A.15): the `TextModel` oracle, seeded ops and their
/// shrinker, generated fixtures, and the work counters. No `flutter_test`,
/// no `package:test`: the app's tests use it too.
library;

export 'src/stats.dart' show CoreStats;
export 'src/testing/fixtures.dart'
    show codeLines, japanese, japaneseAlphabet, mixedEndings, oneLine;
export 'src/testing/ops.dart'
    show
        Cancel,
        Commit,
        ComposeStart,
        ComposeUpdate,
        Delete,
        External,
        Fold,
        Indent,
        Insert,
        MoveCaret,
        Newline,
        Op,
        OpMix,
        Outdent,
        Paste,
        Redo,
        Replace,
        Save,
        SetSelection,
        TypeGrapheme,
        Undo,
        Unfold,
        longLine,
        ops,
        resolveLine,
        resolveOffset,
        textPool;
export 'src/testing/shrink.dart' show opsLiteral, shrink;
export 'src/testing/text_model.dart' show TextModel;
