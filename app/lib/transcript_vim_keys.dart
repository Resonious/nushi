import 'package:flutter/services.dart';
import 'package:nushi/conventions.dart';
import 'package:nushi/keys.dart' show cmdPressed;
import 'package:nushi/sumi_keys.dart' show appOwns;

/// A key the transcript's Vim keys read: what it is, not yet what it
/// does, which depends on the mode and on a key pending before it.
enum VimKey {
  /// `h`, ←.
  left,

  /// `l`, →.
  right,

  /// `j`, ↓.
  down,

  /// `k`, ↑.
  up,

  /// `w`: a word's start; after `i` or `a`, a word.
  word,

  /// `b`.
  wordBack,

  /// `e`.
  wordEnd,

  /// `0`.
  lineStart,

  /// `$`.
  lineEnd,

  /// `{`.
  blockStart,

  /// `}`.
  blockEnd,

  /// ⌃D.
  halfDown,

  /// ⌃U.
  halfUp,

  /// `g`, of `gg`.
  g,

  /// `G`.
  last,

  /// `v`.
  visual,

  /// `V`.
  visualLine,

  /// `o`.
  swap,

  /// `i`: to the box in Normal, an inner text object in Visual.
  inner,

  /// `a`: to the box in Normal, a text object in Visual.
  around,

  /// `A`.
  append,

  /// `I`.
  insert,

  /// `p`, after `i` or `a`: a block.
  block,

  /// `y`.
  yank,

  /// ⌘C (Ctrl+C where Control is the command key).
  copy,

  /// `r`.
  reply,

  /// `s`.
  side,

  /// Esc and ⌃[.
  escape,

  /// 1 to 9: no counts.
  count,

  /// Any other key: no meaning, swallowed.
  other,
}

/// What [e] is to the transcript's Vim keys, or null for a key that
/// passes on: a modifier pressed alone (Shift before a capital); an app
/// key with ⌘, Control or Alt (`appOwns`) but ⌃D, ⌃U and ⌃[, which the
/// mode takes; Control+C on the Mac (stop); Tab; PageUp and PageDown.
/// The command key with C is [VimKey.copy]. Letters are read by their
/// logical key (any layout), symbols by the character typed, ⌥ allowed
/// on the Mac and AltGr on Windows, which type them on other layouts
/// (`{` is ⌥8 on a German Mac). Control is physical Control on every
/// platform but in ⌘C's place.
VimKey? vimKeyOf(KeyEvent e) {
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
    return cmdPressed() && !alt && !shift ? VimKey.copy : null;
  }
  if (ctrl && !meta && !alt && !shift) {
    switch (k) {
      case LogicalKeyboardKey.keyD:
        return VimKey.halfDown;
      case LogicalKeyboardKey.keyU:
        return VimKey.halfUp;
      case LogicalKeyboardKey.bracketLeft:
        return VimKey.escape;
    }
  }
  if (appOwns(e)) return null;
  if (k == LogicalKeyboardKey.escape) return VimKey.escape;
  final altGr = conventions.altGr && ctrl && alt;
  if (!meta && (!ctrl || altGr)) {
    if (_symbol(e.character) case final s?) return s;
  }
  if (meta || ctrl || alt) return VimKey.other;
  return switch (k) {
    LogicalKeyboardKey.arrowLeft when !shift => VimKey.left,
    LogicalKeyboardKey.arrowRight when !shift => VimKey.right,
    LogicalKeyboardKey.arrowDown when !shift => VimKey.down,
    LogicalKeyboardKey.arrowUp when !shift => VimKey.up,
    _ => _letter(k, shift: shift),
  };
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

VimKey? _symbol(String? c) => switch (c) {
  '0' => VimKey.lineStart,
  r'$' => VimKey.lineEnd,
  '{' => VimKey.blockStart,
  '}' => VimKey.blockEnd,
  '1' || '2' || '3' || '4' || '5' || '6' || '7' || '8' || '9' => VimKey.count,
  _ => null,
};

VimKey _letter(LogicalKeyboardKey k, {required bool shift}) => shift
    ? switch (k) {
        LogicalKeyboardKey.keyG => VimKey.last,
        LogicalKeyboardKey.keyV => VimKey.visualLine,
        LogicalKeyboardKey.keyA => VimKey.append,
        LogicalKeyboardKey.keyI => VimKey.insert,
        _ => VimKey.other,
      }
    : switch (k) {
        LogicalKeyboardKey.keyH => VimKey.left,
        LogicalKeyboardKey.keyL => VimKey.right,
        LogicalKeyboardKey.keyJ => VimKey.down,
        LogicalKeyboardKey.keyK => VimKey.up,
        LogicalKeyboardKey.keyW => VimKey.word,
        LogicalKeyboardKey.keyB => VimKey.wordBack,
        LogicalKeyboardKey.keyE => VimKey.wordEnd,
        LogicalKeyboardKey.keyG => VimKey.g,
        LogicalKeyboardKey.keyV => VimKey.visual,
        LogicalKeyboardKey.keyO => VimKey.swap,
        LogicalKeyboardKey.keyI => VimKey.inner,
        LogicalKeyboardKey.keyA => VimKey.around,
        LogicalKeyboardKey.keyP => VimKey.block,
        LogicalKeyboardKey.keyY => VimKey.yank,
        LogicalKeyboardKey.keyR => VimKey.reply,
        LogicalKeyboardKey.keyS => VimKey.side,
        _ => VimKey.other,
      };
