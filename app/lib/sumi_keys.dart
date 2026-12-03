import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/acts.dart';
import 'package:nushi/conventions.dart' show CommandKey;
import 'package:nushi/key_choice.dart' show rebindable, sameKey;
import 'package:nushi/keys.dart';
import 'package:nushi/preview_marks.dart' show wrapKey;
import 'package:sumi/sumi.dart'
    show CodeKey, CodeText, CodeTextController, CodeTextKeys;

// The code view's keys the app owns (spec C.1.3, C.1.5): the editor's
// fold and unfold keys (⌥⌘[ and ⌥⌘], Ctrl+- and Ctrl+=), its comment key
// (⌘/, Ctrl+/) and its go to line key (⌃G, Ctrl+Shift+G) as the app's
// settable Cmds, their Acts in the View group (`acts.dart`), the app's
// own keys the view passes on, the tooltips the fold column shows with
// its keys, and the palette's rows for the focused code view's folds.

/// ⌥⌘[: folds the innermost block at the caret in a focused code view,
/// again the next one out (VS Code's key on the Mac). On Linux and
/// Windows Ctrl+-, JetBrains' there (Control and `[` is Escape, and
/// VS Code's Ctrl+Shift+[ is the previous tab's key in Nushi).
const foldKey = Cmd(
  LogicalKeyboardKey.bracketLeft,
  alt: true,
  linux: SingleActivator(LogicalKeyboardKey.minus, control: true),
  id: 'fold',
);

/// ⌥⌘]: unfolds the fold at the caret in a focused code view (VS
/// Code's). On Linux and Windows Ctrl+=, JetBrains'.
const unfoldKey = Cmd(
  LogicalKeyboardKey.bracketRight,
  alt: true,
  linux: SingleActivator(LogicalKeyboardKey.equal, control: true),
  id: 'unfold',
);

/// ⌘/: comments out the caret's or selected lines in a focused code
/// editor, or back in when all are (every code editor's key). On Linux
/// and Windows Ctrl+/.
const commentKey = Cmd(LogicalKeyboardKey.slash, id: 'comment');

/// ⌃G: asks for a line to go to in a focused code view (a Mac text
/// editor's Go to Line). On Linux and Windows Ctrl+Shift+G: Ctrl+G is
/// GitHub's there.
const goToLineKey = Cmd(
  LogicalKeyboardKey.keyG,
  command: false,
  ctrl: true,
  linux: SingleActivator(LogicalKeyboardKey.keyG, control: true, shift: true),
  id: 'goToLine',
);

/// The bindings a code view passes to its `CodeText`: the fold, unfold,
/// comment and go to line commands on the keys chosen in Settings, the
/// app's own keys passed on to it, and the fold column's tooltips with
/// their key ("Fold ⌥⌘["). Cheap: a new object lays out nothing, so a
/// view builds it in `build`.
CodeTextKeys codeTextKeys() => CodeTextKeys(
  overrides: {
    CodeKey.fold: _held(foldKey, _foldToo),
    CodeKey.unfold: _held(unfoldKey, _unfoldToo),
    CodeKey.toggleComment: _held(commentKey, _noneToo),
    CodeKey.goToLine: _held(goToLineKey, _noneToo),
  },
  passThrough: appOwns,
  tooltipFor: _tooltip,
);

/// Whether [e] is a key the app binds wherever the focus is ([appKeys]),
/// less those a code view keeps for its own moves ([actKeyTaken]: Alt+Left
/// and Alt+Right where the command key is Control), or a Wrap lines key
/// chosen in Settings (the default ⌥Z types its character in a code
/// editor): a focused code view passes it on to the app before its own
/// commands and its text keys (spec B.9.2 step 2), so a key chosen in
/// Settings reaches its action from there too.
bool appOwns(KeyEvent e) {
  final keys = HardwareKeyboard.instance;
  for (final MapEntry(:key, value: intent) in appKeys.entries) {
    if (!key.accepts(e, keys)) continue;
    if (intent is RunActIntent && actKeyTaken(intent.act)) continue;
    return true;
  }
  return wrapKey.chosen && wrapKey.accepts(e, keys);
}

/// [key] as held now, or null (no key: the command is unbound); on its
/// default where Control is the command key, with [too] (spec B.8.3: the
/// numpad's, and `=` with Shift, which JIS keyboards need), less any of
/// them another binding holds now: the code view takes its keys before
/// the app's shortcuts, so an extra a user gave a binding in Settings
/// would otherwise never reach it.
List<ShortcutActivator>? _held(Cmd key, List<SingleActivator> Function() too) {
  final a = key.single;
  if (a == null) return null;
  return [
    _Held(key, a),
    if (!key.chosen && commandKey == CommandKey.control)
      for (final extra in too())
        if (!_heldElsewhere(extra, key)) extra,
  ];
}

/// Whether a binding other than [own] is held with [extra] now.
bool _heldElsewhere(SingleActivator extra, Cmd own) => rebindable.any(
  (b) => !identical(b, own) && b.single != null && sameKey(b.single!, extra),
);

List<SingleActivator> _noneToo() => const [];

List<SingleActivator> _foldToo() => const [
  SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true),
];

List<SingleActivator> _unfoldToo() => const [
  SingleActivator(LogicalKeyboardKey.equal, control: true, shift: true),
  SingleActivator(LogicalKeyboardKey.numpadAdd, control: true),
];

String _tooltip(CodeKey key, String words) => switch (key) {
  CodeKey.fold => _withKey(words, foldKey),
  CodeKey.unfold => _withKey(words, unfoldKey),
  _ => words,
};

String _withKey(String words, Cmd key) => switch (keyLabel(key)) {
  '' => words,
  final label => '$words $label',
};

/// A [Cmd]'s key as held now, taken as the app takes it ([Cmd.accepts]:
/// a chosen ⇧ key as the character ⇧ makes of it too), so the code view
/// and the app agree on what the key is.
final class _Held extends SingleActivator {
  new(this._key, SingleActivator a)
    : super(
        a.trigger,
        control: a.control,
        shift: a.shift,
        alt: a.alt,
        meta: a.meta,
        includeRepeats: a.includeRepeats,
      );

  final Cmd _key;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      _key.accepts(event, state);
}

/// The palette's rows for the code view with the focus: Fold and Unfold
/// at its caret, Fold all and Unfold all, each off while it has nothing
/// to do, and all off with no code view focused.
List<AppAction> codeFoldActions() {
  final c = _focusedCode();
  final folded = c != null && !c.folds.isEmpty;
  final caret = c?.document.lineAt(c.selection.primary.head) ?? 0;
  return [
    AppAction(
      Act.fold,
      'Fold',
      enabled: c != null && c.canFold(caret),
      run: () {
        c!.fold(caret);
      },
    ),
    AppAction(
      Act.unfold,
      'Unfold',
      enabled: c != null && c.canUnfold(caret),
      run: () {
        c!.unfold(caret);
      },
    ),
    AppAction(
      Act.foldAll,
      'Fold all',
      enabled: c != null && c.canFoldAll,
      run: () => c!.foldAll(),
    ),
    AppAction(
      Act.unfoldAll,
      'Unfold all',
      enabled: folded,
      run: () => c!.unfoldAll(),
    ),
  ];
}

/// The controller of the code view with the focus, if any.
CodeTextController? _focusedCode() => FocusManager
    .instance
    .primaryFocus
    ?.context
    ?.findAncestorWidgetOfExactType<CodeText>()
    ?.controller;
