import 'package:flutter/services.dart';
import 'package:nushi/conventions.dart';
import 'package:nushi/keys.dart' show cmdPressed;
import 'package:nushi/sumi_keys.dart' show appOwns;
import 'package:nushi/transcript_vim_table.dart';

/// What [e] is to the transcript's Vim keys ([VimToken]), or null for a
/// key that passes on: a modifier pressed alone (Shift before a capital);
/// an app key with ⌘, Control or Alt (`appOwns`), but Control with a
/// letter that [table] binds (⌃D, ⌃U) and ⌃[ (Esc), which the mode
/// takes; Control+C on the Mac (stop); Tab; PageUp and PageDown. The
/// command key with C is [vimCopy]. Letters are named by their logical
/// key (any layout); other keys by the character typed, ⌥ allowed on the
/// Mac and AltGr on Windows, which type symbols on other layouts (`{` is
/// ⌥8 on a German Mac). Control is physical Control on every platform
/// but in ⌘C's place. A key no binding can name (Shift with an arrow,
/// Home, ⌘ with a letter) has an empty name: it means nothing, and is
/// swallowed.
VimToken? vimTokenOf(KeyEvent e, VimKeyTable table) {
  final keys = HardwareKeyboard.instance;
  final k = e.logicalKey;
  final meta = keys.isMetaPressed;
  final ctrl = keys.isControlPressed;
  final alt = keys.isAltPressed;
  final shift = keys.isShiftPressed;
  if (_modifiers.contains(k) ||
      k == LogicalKeyboardKey.pageUp ||
      k == LogicalKeyboardKey.pageDown ||
      k == LogicalKeyboardKey.tab) {
    return null;
  }
  if ((ctrl || meta) && k == LogicalKeyboardKey.keyC) {
    return cmdPressed() && !alt && !shift ? (key: vimCopy, char: null) : null;
  }
  if (ctrl && !meta && !alt && !shift) {
    if (k == LogicalKeyboardKey.bracketLeft) return (key: vimEsc, char: null);
    if (_letter(k) case final l?) {
      final name = 'Ctrl+${l.toUpperCase()}';
      if (table.binds(name)) return (key: name, char: null);
    }
  }
  if (appOwns(e)) return null;
  if (k == LogicalKeyboardKey.escape) return (key: vimEsc, char: null);
  if (_arrows[k] case final arrow?) {
    return (key: meta || ctrl || alt || shift ? '' : arrow, char: null);
  }
  final c = e.character;
  final typed = c != null && _printable(c) ? c : null;
  if (!meta && !ctrl && !alt) {
    if (_letter(k) case final l?) {
      return (key: shift ? l.toUpperCase() : l, char: typed ?? l);
    }
  }
  final altGr = conventions.altGr && ctrl && alt;
  if (typed != null && !meta && (!ctrl || altGr)) {
    return (key: typed, char: typed);
  }
  return (key: '', char: null);
}

/// The keys held for another's sake: alone they mean nothing to the mode.
final Set<LogicalKeyboardKey> _modifiers = {
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.altGraph,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
  LogicalKeyboardKey.capsLock,
  LogicalKeyboardKey.fn,
};

/// The arrows by their names in a binding ([vimArrows]).
final Map<LogicalKeyboardKey, String> _arrows = {
  LogicalKeyboardKey.arrowLeft: 'Left',
  LogicalKeyboardKey.arrowRight: 'Right',
  LogicalKeyboardKey.arrowDown: 'Down',
  LogicalKeyboardKey.arrowUp: 'Up',
};

/// [k]'s letter, lowercase, if it is one of A to Z.
String? _letter(LogicalKeyboardKey k) {
  final id = k.keyId;
  return id >= LogicalKeyboardKey.keyA.keyId &&
          id <= LogicalKeyboardKey.keyZ.keyId
      ? String.fromCharCode(id)
      : null;
}

/// Whether [c] is a character a key typed to be read: not a control
/// character, nor one of the private ones macOS gives function keys.
bool _printable(String c) {
  if (c.isEmpty) return false;
  final u = c.codeUnitAt(0);
  return u >= 0x20 && u != 0x7F && (u < 0xE000 || u > 0xF8FF);
}
