import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/input/edit_commands.dart';
import 'package:sumi/src/input/kill_buffer.dart';

// B.9.3's key tables. Moves are named by their AppKit selector, so one
// command table serves selectors (macOS editable, S4), keys by selector
// name (macOS read-only, the web) and keys (Linux, Windows). The editor's
// own commands a host may rebind are CodeKey's, with their defaults here.

/// A key and the selectors it runs, in order.
typedef KeyRow = (SingleActivator key, List<String> selectors);

typedef _K = LogicalKeyboardKey;

SingleActivator _k(
  LogicalKeyboardKey key, {
  bool meta = false,
  bool control = false,
  bool alt = false,
  bool shift = false,
}) =>
    SingleActivator(key, meta: meta, control: control, alt: alt, shift: shift);

/// [selector] and its `AndModifySelection` form on [key] and Shift+[key].
List<KeyRow> _both(
  LogicalKeyboardKey key,
  String selector, {
  bool meta = false,
  bool control = false,
  bool alt = false,
}) => [
  (_k(key, meta: meta, control: control, alt: alt), [selector]),
  (
    _k(key, meta: meta, control: control, alt: alt, shift: true),
    ['${selector}AndModifySelection'],
  ),
];

/// macOS (StandardKeyBinding.dict, B.9.3), the rows read-only mode keeps.
final List<KeyRow> macKeys = [
  ..._both(_K.arrowLeft, 'moveLeft'),
  ..._both(_K.arrowRight, 'moveRight'),
  ..._both(_K.arrowUp, 'moveUp'),
  ..._both(_K.arrowDown, 'moveDown'),
  ..._both(_K.arrowLeft, 'moveWordLeft', alt: true),
  ..._both(_K.arrowRight, 'moveWordRight', alt: true),
  ..._both(_K.arrowLeft, 'moveToLeftEndOfLine', meta: true),
  ..._both(_K.arrowRight, 'moveToRightEndOfLine', meta: true),
  ..._both(_K.arrowUp, 'moveToBeginningOfDocument', meta: true),
  ..._both(_K.arrowDown, 'moveToEndOfDocument', meta: true),
  (_k(_K.arrowUp, alt: true), ['moveBackward', 'moveToBeginningOfParagraph']),
  (_k(_K.arrowDown, alt: true), ['moveForward', 'moveToEndOfParagraph']),
  (
    _k(_K.arrowUp, alt: true, shift: true),
    ['moveParagraphBackwardAndModifySelection'],
  ),
  (
    _k(_K.arrowDown, alt: true, shift: true),
    ['moveParagraphForwardAndModifySelection'],
  ),
  ..._both(_K.keyA, 'moveToBeginningOfParagraph', control: true),
  ..._both(_K.keyE, 'moveToEndOfParagraph', control: true),
  ..._both(_K.keyF, 'moveForward', control: true),
  ..._both(_K.keyB, 'moveBackward', control: true),
  ..._both(_K.keyN, 'moveDown', control: true),
  ..._both(_K.keyP, 'moveUp', control: true),
  ..._both(_K.keyF, 'moveWordForward', control: true, alt: true),
  ..._both(_K.keyB, 'moveWordBackward', control: true, alt: true),
  (_k(_K.pageUp), ['scrollPageUp']),
  (_k(_K.pageDown), ['scrollPageDown']),
  (_k(_K.pageUp, shift: true), ['pageUpAndModifySelection']),
  (_k(_K.pageDown, shift: true), ['pageDownAndModifySelection']),
  (_k(_K.pageUp, alt: true), ['pageUp']),
  (_k(_K.pageDown, alt: true), ['pageDown']),
  ..._both(_K.keyV, 'pageDown', control: true),
  (_k(_K.home), ['scrollToBeginningOfDocument']),
  (_k(_K.end), ['scrollToEndOfDocument']),
  (_k(_K.home, shift: true), ['moveToBeginningOfDocumentAndModifySelection']),
  (_k(_K.end, shift: true), ['moveToEndOfDocumentAndModifySelection']),
  (_k(_K.keyL, control: true), ['centerSelectionInVisibleArea']),
];

/// Linux and Windows (Flutter's `_linuxShortcuts` and `_windowsShortcuts`
/// set, bound by the editor itself); Alt+← and Alt+→ on Linux only.
List<KeyRow> _pcKeys({required bool linux}) => [
  ..._both(_K.arrowLeft, 'moveLeft'),
  ..._both(_K.arrowRight, 'moveRight'),
  ..._both(_K.arrowUp, 'moveUp'),
  ..._both(_K.arrowDown, 'moveDown'),
  ..._both(_K.arrowLeft, 'moveWordLeft', control: true),
  ..._both(_K.arrowRight, 'moveWordRight', control: true),
  ..._both(_K.home, 'moveToLeftEndOfLine'),
  ..._both(_K.end, 'moveToRightEndOfLine'),
  if (linux) (_k(_K.arrowLeft, alt: true), ['moveToBeginningOfParagraph']),
  if (linux) (_k(_K.arrowRight, alt: true), ['moveToEndOfParagraph']),
  ..._both(_K.home, 'moveToBeginningOfDocument', control: true),
  ..._both(_K.end, 'moveToEndOfDocument', control: true),
  ..._both(_K.pageUp, 'pageUp'),
  ..._both(_K.pageDown, 'pageDown'),
];

/// Linux's table.
final List<KeyRow> linuxKeys = _pcKeys(linux: true);

/// Windows' table.
final List<KeyRow> windowsKeys = _pcKeys(linux: false);

/// macOS editable: Home and End move to the row's start and end, the
/// same moves as ⌘← and ⌘→, and with ⇧ extend to them, as re_editor and
/// JetBrains do; taken by key in step 3 of B.9.2, in place of the Dict's
/// scroll and document extend, which read-only views keep.
final List<KeyRow> macEditableLineKeys = [
  ..._both(_K.home, 'moveToLeftEndOfLine'),
  ..._both(_K.end, 'moveToRightEndOfLine'),
];

/// A key and the editing command it runs.
typedef EditRow = (SingleActivator key, EditCommand command);

/// macOS editable: the keys the editor takes by key in step 3 of B.9.2,
/// not composing, so AppKit's own action of them never runs (B-D21):
/// ⌥⇥, ⌥⏎, ⌃⏎, ⌃O, ⌃K and ⌃Y; also ⌃H and ⌃D, the Dict's
/// `deleteBackward:` and `deleteForward:`, which give the same edit by key.
final List<EditRow> macOwnKeys = [
  (_k(_K.tab, alt: true), EditCommand.literalTab),
  (_k(_K.enter, alt: true), EditCommand.newline),
  (_k(_K.enter, control: true), EditCommand.newline),
  (_k(_K.keyO, control: true), EditCommand.openLine),
  (_k(_K.keyK, control: true), EditCommand.kill),
  (_k(_K.keyY, control: true), EditCommand.yank),
  (_k(_K.keyH, control: true), EditCommand.deleteBackward),
  (_k(_K.keyD, control: true), EditCommand.deleteForward),
];

/// The text AppKit's own action of [command] would insert, so a delta
/// inserting it for the same key-down is its echo (B-TABLE-6); null for a
/// command whose action inserts nothing. ⌃⏎'s `insertLineBreak:` may send
/// U+2028 (H6); ⌃Y's is the kill buffer as it stands.
Set<String>? echoTexts(EditCommand command) => switch (command) {
  EditCommand.literalTab => const {'\t'},
  EditCommand.newline => const {'\n', '\u2028'},
  EditCommand.openLine => const {'\n'},
  EditCommand.yank => {KillBuffer.text},
  _ => null,
};

/// Linux and Windows editable: the editing rows of B.9.3's table that are
/// not the editor's rebindable commands (`CodeKey`), handled in Dart by
/// key (B.9.2 step 6). Ctrl+Backspace and Ctrl+Delete delete a word, by
/// the platforms' convention; Shift+Backspace is Backspace, as in a text
/// field.
final List<EditRow> pcEditKeys = [
  (_k(_K.backspace), EditCommand.deleteBackward),
  (_k(_K.backspace, shift: true), EditCommand.deleteBackward),
  (_k(_K.delete), EditCommand.deleteForward),
  (_k(_K.backspace, control: true), EditCommand.deleteWordBackward),
  (_k(_K.delete, control: true), EditCommand.deleteWordForward),
];

/// macOS editable: the AppKit selectors that edit (B.9.3), by name
/// without the colon, and the command each runs.
const Map<String, EditCommand> macEditSelectors = {
  'deleteBackward': EditCommand.deleteBackward,
  'deleteForward': EditCommand.deleteForward,
  'deleteBackwardByDecomposingPreviousCharacter': EditCommand.deleteDecomposing,
  'deleteWordBackward': EditCommand.deleteWordBackward,
  'deleteWordForward': EditCommand.deleteWordForward,
  'deleteToBeginningOfLine': EditCommand.deleteToLineStart,
  'deleteToEndOfLine': EditCommand.deleteToLineEnd,
  'deleteToEndOfParagraph': EditCommand.kill,
  'yank': EditCommand.yank,
  'transpose': EditCommand.transpose,
  'insertNewline': EditCommand.newline,
  'insertLineBreak': EditCommand.newline,
  'insertNewlineIgnoringFieldEditor': EditCommand.newline,
  'insertTab': EditCommand.indent,
  'insertBacktab': EditCommand.outdent,
  'insertTabIgnoringFieldEditor': EditCommand.literalTab,
};

/// macOS: the selectors B.9.3 ignores, by name without the colon; any
/// delta AppKit's own action sends for the same key-down is the text.
const Set<String> ignoredSelectors = {
  'complete',
  'insertSingleQuoteIgnoringSubstitution',
  'insertDoubleQuoteIgnoringSubstitution',
  'insertRightToLeftSlash',
  'delete',
  'selectNextKeyView',
  'selectPreviousKeyView',
  'noop',
};

/// Whether [selector] (without its colon) is one B.9.3 ignores: the
/// list above and the writing-direction selectors (⌃⌘← ⌃⌘→ ⌃⌘↓).
bool isIgnoredSelector(String selector) =>
    ignoredSelectors.contains(selector) ||
    selector.contains('WritingDirection');

/// The editing command a `CodeKey` runs in an editable view; null for the
/// ones that do not edit (go to line, fold, unfold, select all, copy).
EditCommand? editOf(CodeKey key) => switch (key) {
  CodeKey.indent => EditCommand.indent,
  CodeKey.outdent => EditCommand.outdent,
  CodeKey.toggleComment => EditCommand.toggleComment,
  CodeKey.undo => EditCommand.undo,
  CodeKey.redo => EditCommand.redo,
  CodeKey.cut => EditCommand.cut,
  CodeKey.paste => EditCommand.paste,
  CodeKey.moveLineUp => EditCommand.moveLinesUp,
  CodeKey.moveLineDown => EditCommand.moveLinesDown,
  CodeKey.deleteToLineStart => EditCommand.deleteToLineStart,
  CodeKey.deleteToLineEnd => EditCommand.deleteToLineEnd,
  CodeKey.goToLine ||
  CodeKey.fold ||
  CodeKey.unfold ||
  CodeKey.selectAll ||
  CodeKey.copy => null,
};

/// Whether the platform's keys are the Mac's (⌘ for the command key).
bool get isMacKeys => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => true,
  _ => false,
};

/// The key table of `defaultTargetPlatform`.
List<KeyRow> get platformKeys => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => macKeys,
  TargetPlatform.windows => windowsKeys,
  _ => linuxKeys,
};

/// The default activators of [key] on `defaultTargetPlatform` (B.9.3,
/// B-D16).
List<ShortcutActivator> defaultKeys(CodeKey key) {
  final mac = isMacKeys;
  SingleActivator cmd(LogicalKeyboardKey k, {bool shift = false}) =>
      _k(k, meta: mac, control: !mac, shift: shift);
  return switch (key) {
    CodeKey.indent => [_k(_K.tab)],
    CodeKey.outdent => [_k(_K.tab, shift: true)],
    CodeKey.toggleComment => [cmd(_K.slash)],
    CodeKey.goToLine =>
      mac ? [_k(_K.keyG, control: true)] : [cmd(_K.keyG, shift: true)],
    // B.8.3: on Linux and Windows the numpad's - and + too, and Unfold
    // with or without Shift (on JIS `=` is Shift+`-`, and a
    // SingleActivator matches Shift exactly).
    CodeKey.fold =>
      mac
          ? [_k(_K.bracketLeft, meta: true, alt: true)]
          : [cmd(_K.minus), cmd(_K.numpadSubtract)],
    CodeKey.unfold =>
      mac
          ? [_k(_K.bracketRight, meta: true, alt: true)]
          : [cmd(_K.equal), cmd(_K.equal, shift: true), cmd(_K.numpadAdd)],
    CodeKey.undo => [cmd(_K.keyZ)],
    CodeKey.redo => [cmd(_K.keyZ, shift: true), if (!mac) cmd(_K.keyY)],
    CodeKey.selectAll => [cmd(_K.keyA)],
    CodeKey.copy => [cmd(_K.keyC), if (!mac) cmd(_K.insert)],
    CodeKey.cut => [cmd(_K.keyX), if (!mac) _k(_K.delete, shift: true)],
    CodeKey.paste => [cmd(_K.keyV), if (!mac) _k(_K.insert, shift: true)],
    CodeKey.moveLineUp => [_k(_K.arrowUp, alt: true)],
    CodeKey.moveLineDown => [_k(_K.arrowDown, alt: true)],
    CodeKey.deleteToLineStart =>
      mac ? [cmd(_K.backspace)] : [cmd(_K.backspace, shift: true)],
    CodeKey.deleteToLineEnd =>
      mac ? [cmd(_K.delete)] : [cmd(_K.delete, shift: true)],
  };
}
