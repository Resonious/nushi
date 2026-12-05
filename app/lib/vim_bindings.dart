import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:nushi/conventions.dart' show CommandKey;
import 'package:nushi/keys.dart' show commandKey;
import 'package:nushi/settings.dart' show vimBindings;
import 'package:nushi/transcript_vim_actions.dart';
import 'package:nushi/transcript_vim_table.dart';

// The Vim keys' bindings as chosen in Settings › Keyboard shortcuts (ADR
// 0157): the saved choices read into the table a press looks keys up in,
// built again only when they or the command key change, so a change
// reaches every open chat at its next press; the chat's enter and stop
// keys from it; and the changes the page makes.

/// The bindings now, as a press reads them: the actions' defaults with
/// the keys chosen in their place ([vimBindings]).
VimKeyTable get vimKeyTable => _now.table;

/// The key that starts Normal mode now: Esc, or Control with a letter.
SingleActivator get vimEnterKey => _now.enter;

/// The key that stops a chat's turn with the Vim keys on: Control with a
/// letter, C by default (Ctrl+C on Linux and Windows).
SingleActivator get vimStopKey => _now.stop;

/// The chords the Vim keys hold beside the app's shortcuts, each with its
/// binding's name: the enter key when it isn't Esc (pressed in the
/// message box, where the app's keys work too), and where Control is the
/// command key each action's Control and a letter, which the mode takes
/// before the app's. The app's rows refuse them while the setting is on.
List<(String, SingleActivator)> get vimHeldChords => [
  if (vimKeyTable.enter != vimEsc) (VimChatKey.enter.name, vimEnterKey),
  if (commandKey == CommandKey.control)
    for (final a in VimAction.values)
      for (final k in vimShownKeys(a.name))
        if (vimChord(k) case final c? when k != vimEsc) (a.name, c),
];

/// The bindings' names in the page's order: the enter key, the actions,
/// the stop key.
final List<String> vimBindingIds = [
  VimChatKey.enter.name,
  for (final a in VimAction.values) a.name,
  VimChatKey.stop.name,
];

/// The keys binding [id] has by default here (the command key now); none
/// for a name this app doesn't know.
List<String> vimDefaultKeys(String id) {
  if (_chatKeys[id] case final c?) return [c.key];
  return _actions[id]?.defaults ?? const [];
}

/// The keys binding [id] has now: those chosen, if they can be read, else
/// its default; none for one chosen to have none. What the page shows,
/// whether the table could place them or not.
List<String> vimKeysOf(String id) =>
    _readable(id, vimBindings.value[id]) ?? vimDefaultKeys(id);

/// The keys binding [id] is placed with in the table now: an action's
/// [vimKeysOf], or its default where those weren't used, or none; a chat
/// key's in the table.
List<String> vimShownKeys(String id) {
  final table = vimKeyTable;
  if (_chatKeys[id] case final c?) {
    return [if (c == VimChatKey.enter) table.enter else table.stop];
  }
  final a = _actions[id];
  final keys = vimKeysOf(id);
  if (a == null || keys.isEmpty) return keys;
  final placed = table.keysOf(a, visual: a.mode == VimIn.visual);
  for (final k in [keys, vimDefaultKeys(id)]) {
    if (k.isNotEmpty && placed == k.join()) return k;
  }
  return const [];
}

/// Whether keys are chosen for binding [id] that can be read and aren't
/// its default: its row offers Reset.
bool vimKeysChosen(String id) => switch (_readable(id, vimBindings.value[id])) {
  final k? => !listEquals(k, vimDefaultKeys(id)),
  null => false,
};

/// Whether keys are chosen for any binding this app knows.
bool get anyVimKeysChosen => vimBindingIds.any(vimKeysChosen);

/// Binding [id] held with [keys]; its default takes the entry away.
void chooseVimKeys(String id, List<String> keys) => _change((m) {
  if (listEquals(keys, vimDefaultKeys(id))) {
    m.remove(id);
  } else {
    m[id] = List.unmodifiable(keys);
  }
});

/// Binding [id] back on its default.
void resetVimKeys(String id) => _change((m) => m.remove(id));

/// Every binding this app knows back on its default; a name it doesn't
/// know (a newer app's) is kept.
void resetAllVimKeys() =>
    _change((m) => m.removeWhere((id, _) => _known.contains(id)));

/// Whether an action whose default keys are [own] can have [keys] as
/// far as Esc goes: Esc only alone, and only on the binding whose default
/// it is (Back to Normal), as it lets go of a key pressed before.
bool vimEscFits(List<String> keys, List<String> own) =>
    !keys.contains(vimEsc) || keys.length == 1 && own.contains(vimEsc);

/// Whether [k] is a key a binding can be held with: `Esc`, Control with a
/// letter (`Ctrl+D`), or one character as typed.
bool vimKeyReadable(String k) =>
    k == vimEsc ||
    _controlLetter.hasMatch(k) ||
    k.runes.length == 1 && k.codeUnitAt(0) >= 0x20 && k.codeUnitAt(0) != 0x7F;

/// [key] (`Esc` or `Ctrl+D`) as a chord to look for; null for a character.
SingleActivator? vimChord(String key) {
  if (key == vimEsc) {
    return const SingleActivator(
      LogicalKeyboardKey.escape,
      includeRepeats: false,
    );
  }
  if (!_controlLetter.hasMatch(key)) return null;
  final letter = key.codeUnitAt(key.length - 1) - 0x41;
  return SingleActivator(
    LogicalKeyboardKey(LogicalKeyboardKey.keyA.keyId + letter),
    control: true,
    includeRepeats: false,
  );
}

final _controlLetter = RegExp(r'^Ctrl\+[A-Z]$');

final Map<String, VimAction> _actions = VimAction.values.asNameMap();
final Map<String, VimChatKey> _chatKeys = VimChatKey.values.asNameMap();
final Set<String> _known = {...vimBindingIds};

/// [saved], what is saved for binding [id], if it is keys it can have:
/// an action's none, one or two readable keys; a chat key's one, Esc or
/// Control with a letter for the enter key, Control with a letter for
/// the stop key.
List<String>? _readable(String id, List<String>? saved) {
  if (saved == null || !saved.every(vimKeyReadable)) return null;
  return switch (_chatKeys[id]) {
    VimChatKey.enter when saved.length == 1 && vimChord(saved.single) != null =>
      saved,
    VimChatKey.stop
        when saved.length == 1 && _controlLetter.hasMatch(saved.single) =>
      saved,
    null when _actions.containsKey(id) && saved.length <= 2 => saved,
    _ => null,
  };
}

/// The table and the chat's keys, as last built.
typedef _Built = ({
  VimKeyTable table,
  SingleActivator enter,
  SingleActivator stop,
});

Map<String, List<String>>? _from;
CommandKey? _fromKey;
_Built? _built;

/// The bindings, built again only when the choices (a fresh map each
/// change) or the command key (a test's) changed: a press costs one
/// look at them.
_Built get _now {
  final saved = vimBindings.value;
  if (_built case final b?
      when identical(saved, _from) && commandKey == _fromKey) {
    return b;
  }
  _from = saved;
  _fromKey = commandKey;
  return _built = _build(saved);
}

/// [saved] read into a table: the chosen keys that can be read, aren't
/// the default (which is no choice) and that Esc fits ([vimEscFits]; else
/// the default stays), and the enter key back on Esc where it is the
/// stop key chosen.
_Built _build(Map<String, List<String>> saved) {
  final chosen = <VimAction, List<String>>{
    for (final MapEntry(:key, :value) in saved.entries)
      if ((_actions[key], _readable(key, value)) case (final a?, final k?)
          when vimEscFits(k, a.keys) && !listEquals(k, a.defaults))
        a: k,
  };
  String chat(VimChatKey c) =>
      _readable(c.name, saved[c.name])?.single ?? c.key;
  final stop = chat(VimChatKey.stop);
  final enter = switch (chat(VimChatKey.enter)) {
    final e when e == stop => VimChatKey.enter.key,
    final e => e,
  };
  final table =
      chosen.isEmpty &&
          enter == VimChatKey.enter.key &&
          stop == VimChatKey.stop.key
      ? VimKeyTable.defaults
      : VimKeyTable.of(chosen, enter: enter, stop: stop);
  return (table: table, enter: vimChord(enter)!, stop: vimChord(stop)!);
}

/// [change] made to a fresh copy of the choices: one notice, one save.
void _change(void Function(Map<String, List<String>> m) change) {
  final m = {...vimBindings.value};
  change(m);
  vimBindings.value = m;
}
