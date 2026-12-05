import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:nushi/actions/app_actions.dart' show quitKey;
import 'package:nushi/keys/chat_keys.dart';
import 'package:nushi/keys/key_choice.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/keys/vim_bindings.dart' show vimHeldChords, vimStopKey;
import 'package:nushi/keys/vim_chat_keys.dart';
import 'package:nushi/keys/vim_key_names.dart' show vimBindingName;
import 'package:nushi/native/conventions.dart';
import 'package:nushi/settings/settings.dart' show vimKeysOn;
import 'package:nushi/transcript/vim/transcript_vim_actions.dart'
    show VimChatKey;

// Which keys the user may choose in Settings › Keyboard shortcuts, and why
// not the rest (ADR 0146): the system's, an input method's, a text
// field's own (it would lose it: the app's keys sit closer to the focus
// than Flutter's text editing shortcuts, flutter's
// `widgets/default_text_editing_shortcuts.dart`), and a character ⌥
// types. Some (⌘Tab, ⌘Space, ⇧⌘3–5) never reach the app on a Mac; they
// are listed for the record. And what a focused terminal does with one.

/// ⌘ keys macOS keeps for itself, its apps' menus and the screenshots.
const _macSystem = [
  SingleActivator(LogicalKeyboardKey.keyQ, meta: true),
  SingleActivator(LogicalKeyboardKey.keyQ, meta: true, shift: true),
  SingleActivator(LogicalKeyboardKey.keyQ, meta: true, control: true),
  SingleActivator(LogicalKeyboardKey.keyQ, meta: true, shift: true, alt: true),
  SingleActivator(LogicalKeyboardKey.keyH, meta: true),
  SingleActivator(LogicalKeyboardKey.keyH, meta: true, alt: true),
  SingleActivator(LogicalKeyboardKey.keyM, meta: true),
  SingleActivator(LogicalKeyboardKey.keyD, meta: true, alt: true),
  SingleActivator(LogicalKeyboardKey.tab, meta: true),
  SingleActivator(LogicalKeyboardKey.tab, meta: true, shift: true),
  SingleActivator(LogicalKeyboardKey.tab, meta: true, alt: true),
  SingleActivator(LogicalKeyboardKey.tab, meta: true, alt: true, shift: true),
  SingleActivator(LogicalKeyboardKey.backquote, meta: true),
  SingleActivator(LogicalKeyboardKey.backquote, meta: true, shift: true),
  SingleActivator(LogicalKeyboardKey.space, meta: true),
  SingleActivator(LogicalKeyboardKey.space, meta: true, alt: true),
  SingleActivator(LogicalKeyboardKey.digit3, meta: true, shift: true),
  SingleActivator(LogicalKeyboardKey.digit4, meta: true, shift: true),
  SingleActivator(LogicalKeyboardKey.digit5, meta: true, shift: true),
  SingleActivator(
    LogicalKeyboardKey.digit3,
    meta: true,
    shift: true,
    control: true,
  ),
  SingleActivator(
    LogicalKeyboardKey.digit4,
    meta: true,
    shift: true,
    control: true,
  ),
];

/// The Mac's editing keys every text field has.
const _macField = [
  SingleActivator(LogicalKeyboardKey.keyC, meta: true),
  SingleActivator(LogicalKeyboardKey.keyV, meta: true),
  SingleActivator(LogicalKeyboardKey.keyX, meta: true),
  SingleActivator(LogicalKeyboardKey.keyA, meta: true),
  SingleActivator(LogicalKeyboardKey.keyZ, meta: true),
  SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true),
];

/// Keys a Mac's text field and the code editor keep that hold no letter:
/// ⌥⇥ types a tab, ⌘. is Esc.
const _macEditor = [
  SingleActivator(LogicalKeyboardKey.tab, alt: true),
  SingleActivator(LogicalKeyboardKey.period, meta: true),
];

/// The letters ⌃ moves or edits with in a Mac's text field (Emacs's, in
/// Flutter's map and Cocoa's text bindings).
const _macControlLetters = <LogicalKeyboardKey>[
  LogicalKeyboardKey.keyA,
  LogicalKeyboardKey.keyB,
  LogicalKeyboardKey.keyD,
  LogicalKeyboardKey.keyE,
  LogicalKeyboardKey.keyF,
  LogicalKeyboardKey.keyH,
  LogicalKeyboardKey.keyK,
  LogicalKeyboardKey.keyN,
  LogicalKeyboardKey.keyO,
  LogicalKeyboardKey.keyP,
  LogicalKeyboardKey.keyT,
  LogicalKeyboardKey.keyV,
  LogicalKeyboardKey.keyY,
];

/// The editing keys every text field has on Linux and Windows (Ctrl+Insert
/// too, which the text form has no word for, so it's refused anyway).
const _linuxField = [
  SingleActivator(LogicalKeyboardKey.keyC, control: true),
  SingleActivator(LogicalKeyboardKey.keyV, control: true),
  SingleActivator(LogicalKeyboardKey.keyX, control: true),
  SingleActivator(LogicalKeyboardKey.keyA, control: true),
  SingleActivator(LogicalKeyboardKey.keyZ, control: true),
  SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true),
  SingleActivator(LogicalKeyboardKey.keyY, control: true),
];

/// Keys Linux's desktops and Windows keep (Alt+Space opens the window's
/// menu in GNOME, KDE and Windows).
const _linuxSystem = [
  SingleActivator(LogicalKeyboardKey.space, alt: true),
  SingleActivator(LogicalKeyboardKey.tab, alt: true),
  SingleActivator(LogicalKeyboardKey.tab, alt: true, shift: true),
  SingleActivator(LogicalKeyboardKey.f4, alt: true),
  SingleActivator(LogicalKeyboardKey.delete, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.keyT, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.keyL, control: true, alt: true),
];

/// Keys Linux's desktops keep that Windows doesn't: GNOME's and KDE's
/// Alt+F1 and Alt+F2 (the launcher, Run), mutter's Alt+F7, Alt+F8 and
/// Alt+F10 (move, resize, maximize), GNOME's Alt+` (the app's windows),
/// Ctrl+Alt+Tab, and Ctrl+Alt+F1–F12 (a text console).
const _linuxDesktop = [
  SingleActivator(LogicalKeyboardKey.f1, alt: true),
  SingleActivator(LogicalKeyboardKey.f2, alt: true),
  SingleActivator(LogicalKeyboardKey.f7, alt: true),
  SingleActivator(LogicalKeyboardKey.f8, alt: true),
  SingleActivator(LogicalKeyboardKey.f10, alt: true),
  SingleActivator(LogicalKeyboardKey.backquote, alt: true),
  SingleActivator(LogicalKeyboardKey.tab, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f1, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f2, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f3, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f4, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f5, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f6, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f7, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f8, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f9, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f10, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f11, control: true, alt: true),
  SingleActivator(LogicalKeyboardKey.f12, control: true, alt: true),
];

/// Keys IBus takes on Linux (Windows has none of them): its two emoji keys
/// (so Next typo is F7 there) and its Unicode entry. Ctrl+Space, an input
/// method's switch, is refused on both.
const _ibus = [
  SingleActivator(LogicalKeyboardKey.semicolon, control: true),
  SingleActivator(LogicalKeyboardKey.period, control: true),
  SingleActivator(LogicalKeyboardKey.keyU, control: true, shift: true),
];

const _arrows = <LogicalKeyboardKey>[
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
];

const _erase = <LogicalKeyboardKey>[
  LogicalKeyboardKey.backspace,
  LogicalKeyboardKey.delete,
];

bool _among(SingleActivator k, List<SingleActivator> keys) =>
    keys.any((s) => sameKey(k, s));

bool _isLetter(LogicalKeyboardKey k) =>
    k.keyId >= LogicalKeyboardKey.keyA.keyId &&
    k.keyId <= LogicalKeyboardKey.keyZ.keyId;

/// Why [k] can't be a binding's key, a fixed key's too ([fixedKeys]);
/// null when it can. [own]'s default is always allowed back on its own
/// row (⌥Z is Wrap lines', which only the preview binds, though ⌥Z types
/// Ω elsewhere). Given [own] (an app binding's row, or its saved choice
/// settled), a key the Vim keys hold ([vimHeldChords]) is refused too.
String? refusal(SingleActivator k, {Cmd? own}) {
  if (own != null && sameKey(k, own.standard)) return null;
  if (shortcutText(k) == null) return "This key can't be used";
  final mac = commandKey == CommandKey.meta;
  if (!k.control && !k.alt && !k.meta && !functionKeys.contains(k.trigger)) {
    return mac ? 'Hold ⌘, ⌃ or ⌥ with it' : 'Hold Ctrl or Alt with it';
  }
  final why = mac ? _macRefusal(k) : _linuxRefusal(k);
  if (why != null) return why;
  if (k.trigger == LogicalKeyboardKey.enter) return 'The composer keeps it';
  for (final f in fixedKeys()) {
    if (f.why case final why? when _among(k, f.keys)) return why(keyLabel(k));
  }
  return own == null ? null : _vimHolds(k);
}

/// Why an app binding can't have [k] with the Vim keys on: the enter key
/// chosen off Esc, or an action's Control key, has it ([vimHeldChords]).
String? _vimHolds(SingleActivator k) {
  if (!vimKeysOn) return null;
  for (final (id, chord) in vimHeldChords) {
    if (!sameKey(chord, k)) continue;
    final key = keyLabel(k);
    return id == VimChatKey.enter.name
        ? '$key starts Normal mode'
        : "$key is Vim mode's ${vimBindingName(id)}";
  }
  return null;
}

String? _macRefusal(SingleActivator k) {
  final t = k.trigger;
  // ⌃ and an arrow are Spaces' and Mission Control's.
  if (_among(k, _macSystem) || k.control && _arrows.contains(t)) {
    return 'macOS keeps it';
  }
  if (t == LogicalKeyboardKey.space && k.control && !k.shift && !k.meta) {
    return 'The input method takes it';
  }
  final controlAlone = k.control && !k.alt && !k.shift && !k.meta;
  // ⌥⌘ and an arrow is no field's: Previous and Next chat's.
  if (_among(k, _macField) ||
      _arrows.contains(t) && k.meta != k.alt ||
      _erase.contains(t) ||
      controlAlone && _macControlLetters.contains(t)) {
    return 'A text field keeps it';
  }
  // The code view's own read-only moves (B.9.3, C.1.5): ⌃L, the ⇧⌃ forms
  // of a text field's ⌃ letters, ⌃⌥F and ⌃⌥B with or without ⇧, and ⌥Page
  // Up and Down. The view takes them before the app's shortcuts.
  final page =
      t == LogicalKeyboardKey.pageUp || t == LogicalKeyboardKey.pageDown;
  if (controlAlone && t == LogicalKeyboardKey.keyL ||
      k.control &&
          k.shift &&
          !k.alt &&
          !k.meta &&
          _macControlLetters.contains(t) ||
      k.control &&
          k.alt &&
          !k.meta &&
          (t == LogicalKeyboardKey.keyF || t == LogicalKeyboardKey.keyB) ||
      k.alt && !k.control && !k.meta && page) {
    return 'A text field keeps it';
  }
  // The code editor's own (B.9.3), as in a Mac's text fields: ⌥⇥ types a
  // tab, ⌘. cancels as Esc does. The editor passes the app's keys on
  // before its own, so a chosen one would take them from it.
  if (_among(k, _macEditor)) return 'A text field keeps it';
  if (k.alt &&
      !k.meta &&
      !k.control &&
      (isPrintable(t) || t == LogicalKeyboardKey.space)) {
    return '⌥ and a key types a character';
  }
  return null;
}

String? _linuxRefusal(SingleActivator k) {
  final t = k.trigger;
  final linux = !identical(conventions, windowsConventions);
  if (k.meta || _among(k, _linuxSystem) || linux && _among(k, _linuxDesktop)) {
    return 'The system keeps it';
  }
  if (sameKey(
        k,
        const SingleActivator(LogicalKeyboardKey.space, control: true),
      ) ||
      linux && _among(k, _ibus)) {
    return 'The input method takes it';
  }
  if (_among(k, _linuxField) ||
      (k.control || k.alt) && _arrows.contains(t) ||
      k.control &&
          !k.alt &&
          (t == LogicalKeyboardKey.home || t == LogicalKeyboardKey.end) ||
      _erase.contains(t)) {
    return 'A text field keeps it';
  }
  if (conventions.altGr && k.control && k.alt) {
    return 'Ctrl+Alt is AltGr on Windows';
  }
  return null;
}

/// A key Settings › Keyboard shortcuts lists but won't let change (ADR
/// 0146): its row's `label`, its keys as the row shows them (`shown`),
/// every key it stands for, and why one of them is no binding's, given
/// that key as written (`why`; none for Esc's, which [refusal] refuses as
/// a key with no modifier).
typedef FixedKey = ({
  String label,
  String shown,
  List<SingleActivator> keys,
  String Function(String key)? why,
});

/// The fixed keys, in the page's order: Stop's and Rewind's (Esc's, or
/// with the Vim keys on Stop's ⌃C alone, ADR 0157), the chats' and
/// terminals' numbers, Quit (a menu item macOS provides, Ctrl+Q
/// elsewhere).
List<FixedKey> fixedKeys() {
  const esc = SingleActivator(LogicalKeyboardKey.escape);
  final digits = [for (var n = 1; n <= 9; n++) n];
  return [
    if (vimKeysOn)
      (
        label: 'Stop',
        shown: stopKeyText,
        keys: [vimStopKey],
        why: (key) => '$key stops a turn',
      )
    else ...[
      (label: 'Stop', shown: 'Esc', keys: [esc], why: null),
      (label: 'Rewind', shown: 'Esc Esc', keys: [esc], why: null),
    ],
    (
      label: 'Open chat 1–9',
      shown: '${keyLabel(chatNumberKey(1))}–${keyLabel(chatNumberKey(9))}',
      keys: [for (final n in digits) chatNumberKey(n).standard],
      why: (key) => '$key opens a chat',
    ),
    (
      label: 'Terminal 1–9',
      shown: '${keyLabel(altDigitKey(1))}–${keyLabel(altDigitKey(9))}',
      keys: [for (final n in digits) altDigitKey(n).standard],
      why: (key) => '$key picks a terminal',
    ),
    (
      label: 'Quit',
      shown: keyLabel(quitKey),
      keys: [quitKey.standard],
      why: (_) => 'It quits Nushi',
    ),
  ];
}

/// Whether [a] is one a shell reads where the command key is Control:
/// Ctrl (and Alt) and a letter or one of `[ \ ] / -` and Space, which
/// send a control character (ADR 0104).
bool shellKey(SingleActivator a) =>
    a.control &&
    !a.shift &&
    !a.meta &&
    (_isLetter(a.trigger) ||
        const [
          LogicalKeyboardKey.bracketLeft,
          LogicalKeyboardKey.backslash,
          LogicalKeyboardKey.bracketRight,
          LogicalKeyboardKey.slash,
          LogicalKeyboardKey.minus,
          LogicalKeyboardKey.space,
        ].contains(a.trigger));

/// Whether [a] is one of a focused terminal's own keys.
bool terminalOwns(SingleActivator a) => [
  terminalCopyKey,
  terminalSelectAllKey,
  terminalPasteKey,
  terminalClearKey,
  newTerminalKey,
  closeTerminalKey,
  terminalFindKey,
  for (var n = 1; n <= 9; n++) altDigitKey(n),
].any((t) => sameKey(a, t.standard));

/// Whether a focused terminal passes a chosen [a] on to the app (ADR
/// 0146, amending 0104): never one of its own keys; on the Mac one held
/// with ⌘ (a ⌃ or ⌥ key is the shell's); where the command key is
/// Control, one held with Ctrl that no shell reads as a control character.
bool chosenPasses(SingleActivator a) =>
    !terminalOwns(a) &&
    (commandKey == CommandKey.meta ? a.meta : a.control && !shellKey(a));

/// What to know of a chosen [k]: a focused terminal keeps it, for itself
/// or its shell; null when it passes it on ([chosenPasses], what
/// `terminalPasses` asks of a chosen key).
String? note(SingleActivator k) {
  if (terminalOwns(k)) return 'A focused terminal keeps it';
  if (!chosenPasses(k)) return 'A focused terminal keeps it for the shell';
  return null;
}
