import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/code_text_keys.dart';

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
