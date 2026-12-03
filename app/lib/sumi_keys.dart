import 'package:sumi/sumi.dart' show CodeTextKeys;

// The code view's keys the app owns (spec C.1.3, C.1.5): the editor's
// fold and unfold keys (⌥⌘[ and ⌥⌘], Ctrl+- and Ctrl+=) as the app's
// settable Cmds, their Acts in the View group, and the tooltips the fold
// column shows with them. The signature is S3's freeze; the keys lane
// fills it.

/// The bindings a code view passes to its `CodeText`: the fold and unfold
/// commands on the keys chosen in Settings, and the fold column's
/// tooltips with their key ("Fold ⌥⌘["). Cheap: a new object lays out
/// nothing, so a view builds it in `build`.
CodeTextKeys codeTextKeys() => const CodeTextKeys();
