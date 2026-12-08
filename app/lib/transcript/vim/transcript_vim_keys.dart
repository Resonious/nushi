import 'package:flutter/services.dart';
import 'package:nushi/editor/sumi_keys.dart' show appOwns;
import 'package:nushi/keys/keys.dart' show cmdPressed, commandKey;
import 'package:nushi/native/conventions.dart';
import 'package:nushi/transcript/vim/transcript_vim_table.dart';

/// What [e] is to the transcript's Vim keys ([VimToken]), or null for a
/// key that passes on: a modifier pressed alone (Shift before a capital);
/// [table]'s stop key (Control and C by default, but where Control is the
/// command key: there it is [vimCopy]); an app key with ⌘, Control or Alt
/// (`appOwns`), but Control with a letter that [table] binds (⌃D, ⌃U)
/// and the app doesn't keep, and ⌃[ (Esc), which the mode takes; Control
/// or ⌘ and C otherwise; Tab. The command key with C is [vimCopy], with
/// Shift too [vimCopyOther].
/// Letters are named by their logical key (any layout); other keys by the
/// character typed, ⌥ allowed on the Mac and AltGr on Windows, which type
/// symbols on other layouts (`{` is ⌥8 on a German Mac). Control is
/// physical Control on every platform but in ⌘C's place. A key no binding
/// can name (Shift with an arrow or a page key, Home, ⌘ with a letter)
/// has an empty name: it means nothing, and is swallowed.
VimToken? vimTokenOf(KeyEvent e, VimKeyTable table) {
  final keys = HardwareKeyboard.instance;
  final k = e.logicalKey;
  final meta = keys.isMetaPressed;
  final ctrl = keys.isControlPressed;
  final alt = keys.isAltPressed;
  final shift = keys.isShiftPressed;
  if (_modifiers.contains(k) || k == LogicalKeyboardKey.tab) return null;
  if (k == LogicalKeyboardKey.keyC && cmdPressed() && !alt) {
    return (key: shift ? vimCopyOther : vimCopy, char: null);
  }
  if (ctrl && !meta && !alt && !shift) {
    if (k == LogicalKeyboardKey.bracketLeft) return (key: vimEsc, char: null);
    if (_letter(k) case final l?) {
      final name = _control(l);
      if (name == table.stop) return null;
      if (table.binds(name) && !_appKeeps(e, name)) {
        return (key: name, char: null);
      }
    }
  }
  if ((ctrl || meta) && k == LogicalKeyboardKey.keyC) return null;
  if (appOwns(e)) return null;
  if (k == LogicalKeyboardKey.escape) return (key: vimEsc, char: null);
  if (_fixed[k] case final name?) {
    return (key: meta || ctrl || alt || shift ? '' : name, char: null);
  }
  return _typed(e) ?? (key: '', char: null);
}

/// The name a binding gives the key [e] (`j`, `G`, `$`, `Ctrl+D`, and
/// `Esc` for Esc or ⌃[), as [vimTokenOf] reads it in the mode; null for a
/// key no binding can name (a modifier, Tab, an arrow, a function key, ⌘
/// or Alt with a letter, Control with Shift).
String? vimKeyName(KeyEvent e) {
  final keys = HardwareKeyboard.instance;
  final k = e.logicalKey;
  final meta = keys.isMetaPressed;
  final ctrl = keys.isControlPressed;
  final alt = keys.isAltPressed;
  final shift = keys.isShiftPressed;
  if (_modifiers.contains(k) || k == LogicalKeyboardKey.tab) return null;
  final none = !meta && !alt && !shift;
  if (ctrl && none) {
    if (k == LogicalKeyboardKey.bracketLeft) return vimEsc;
    if (_letter(k) case final l?) return _control(l);
  }
  if (k == LogicalKeyboardKey.escape) return !ctrl && none ? vimEsc : null;
  return _typed(e)?.key;
}

/// [e] as a key that types names it: a letter by its logical key, as
/// typed with Shift or not, its character the one typed; another key by
/// its character, ⌥ allowed on the Mac and AltGr on Windows. Null for a
/// key held with ⌘ or Control (but AltGr), or one that types nothing.
VimToken? _typed(KeyEvent e) {
  final keys = HardwareKeyboard.instance;
  final meta = keys.isMetaPressed;
  final ctrl = keys.isControlPressed;
  final alt = keys.isAltPressed;
  final c = e.character;
  final typed = c != null && _printable(c) ? c : null;
  if (!meta && !ctrl && !alt) {
    if (_letter(e.logicalKey) case final l?) {
      return (key: keys.isShiftPressed ? l.toUpperCase() : l, char: typed ?? l);
    }
  }
  final altGr = conventions.altGr && ctrl && alt;
  if (typed != null && !meta && (!ctrl || altGr)) {
    return (key: typed, char: typed);
  }
  return null;
}

/// Whether the app keeps [e], Control with a letter named [name] that a
/// binding has: where Control is the command key, a key the app owns
/// that no default binding has (one saved by hand, which the page
/// refuses), so the app's shortcut keeps working.
bool _appKeeps(KeyEvent e, String name) =>
    commandKey == CommandKey.control &&
    !VimKeyTable.defaults.binds(name) &&
    appOwns(e);

/// Control with letter [l]'s name in a binding (`Ctrl+D`).
String _control(String l) => 'Ctrl+${l.toUpperCase()}';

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

/// The arrows, the page keys and Enter by their names in a binding
/// ([vimFixed]).
final Map<LogicalKeyboardKey, String> _fixed = {
  LogicalKeyboardKey.arrowLeft: 'Left',
  LogicalKeyboardKey.arrowRight: 'Right',
  LogicalKeyboardKey.arrowDown: 'Down',
  LogicalKeyboardKey.arrowUp: 'Up',
  LogicalKeyboardKey.pageDown: 'PageDown',
  LogicalKeyboardKey.pageUp: 'PageUp',
  LogicalKeyboardKey.enter: 'Enter',
  LogicalKeyboardKey.numpadEnter: 'Enter',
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
