import 'package:nushi/keys/keys.dart' show commandKey;
import 'package:nushi/native/conventions.dart' show CommandKey;
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';

/// A key as the transcript's Vim keys read it: its name in a binding
/// (`key`: a character as typed, `Ctrl+D`, `Esc`, a [vimFixed] key's
/// name, [vimCopy] or [vimCopyOther], or empty for one no binding can
/// name) and the character it typed, if any (`char`), which `f` and `i`
/// read.
typedef VimToken = ({String key, String? char});

/// Esc's name in a binding (⌃[ too).
const vimEsc = 'Esc';

/// The command key with C's name: fixed, it copies a Visual selection.
const vimCopy = 'Copy';

/// The command key with Shift and C's name: fixed, it copies a Visual
/// selection in the form the setting doesn't (`copySelectionAs`).
const vimCopyOther = 'Copy other';

/// The arrows', the page keys' and Enter's names and the actions they are
/// fixed to, each in the modes its action works in: Enter toggles a fold
/// in Normal alone. Enter is fixed, not a binding: a binding's row in
/// Settings takes ⏎ as its end.
const Map<String, VimAction> vimFixed = {
  'Left': VimAction.left,
  'Right': VimAction.right,
  'Down': VimAction.down,
  'Up': VimAction.up,
  'PageDown': VimAction.pageDown,
  'PageUp': VimAction.pageUp,
  'Enter': VimAction.foldToggle,
};

/// The keys of one mode: those that act alone (`one`), the first keys of
/// two-key bindings with what each second key does (`two`), each placed
/// action's keys as written together (`named`), and every key a placed
/// binding has, first or second (`used`).
typedef _ModeKeys = ({
  Map<String, VimAction> one,
  Map<String, Map<String, VimAction>> two,
  Map<VimAction, String> named,
  Set<String> used,
});

/// The Vim keys' bindings for a press to look up, built once from the
/// actions' default keys and those chosen in their place: for Normal and
/// for Visual, the keys that act alone and the first keys of two-key
/// bindings. Digits 1 to 9 start a count and can't begin a binding; a
/// binding of more than two keys, one with the [stop] key in it, or one
/// that clashes with one already placed (the same keys, or one that is
/// the other's first), is left out. As ADR 0146 settles the app's keys,
/// the chosen keys are placed first, then the defaults where they fit,
/// each in [VimAction]'s order, the earlier keeping its keys. The
/// [vimFixed] keys and [vimCopy] are fixed where nothing else took them.
/// The chat's keys ([VimChatKey]) are kept beside: [enter], which starts
/// the mode, and [stop], which the mode passes on.
class VimKeyTable {
  new _(this._normal, this._visual, {required this.enter, required this.stop});

  /// The bindings with [chosen] in place of their actions' defaults where
  /// [command] is the command key (the one now, if not given), and the
  /// chat's [enter] and [stop] keys (their defaults, if not given).
  factory of(
    Map<VimAction, List<String>> chosen, {
    CommandKey? command,
    String? enter,
    String? stop,
  }) {
    final where = command ?? commandKey;
    final stops = stop ?? VimChatKey.stop.key;
    _ModeKeys build({required bool visual}) {
      final one = <String, VimAction>{};
      final two = <String, Map<String, VimAction>>{};
      final named = <VimAction, String>{};
      final order = [
        for (final a in VimAction.values)
          if (chosen.containsKey(a)) a,
        for (final a in VimAction.values)
          if (!chosen.containsKey(a)) a,
      ];
      for (final a in order) {
        if (!a.worksIn(visual: visual)) continue;
        final keys = chosen[a] ?? a.defaultsWith(where);
        if (keys.isEmpty ||
            keys.length > 2 ||
            keys.any((k) => k.isEmpty || k == stops)) {
          continue;
        }
        final first = keys.first;
        if (_counts(first)) continue;
        if (keys.length == 1) {
          if (!one.containsKey(first) && !two.containsKey(first)) {
            one[first] = a;
            named[a] = first;
          }
        } else if (!one.containsKey(first) &&
            !(two[first]?.containsKey(keys[1]) ?? false)) {
          (two[first] ??= {})[keys[1]] = a;
          named[a] = keys.join();
        }
      }
      for (final MapEntry(:key, :value) in vimFixed.entries) {
        if (!value.worksIn(visual: visual)) continue;
        if (!two.containsKey(key)) one.putIfAbsent(key, () => value);
      }
      if (visual && !two.containsKey(vimCopy)) {
        one.putIfAbsent(vimCopy, () => VimAction.yank);
      }
      final used = {
        ...one.keys,
        ...two.keys,
        for (final t in two.values) ...t.keys,
      };
      return (one: one, two: two, named: named, used: used);
    }

    return VimKeyTable._(
      build(visual: false),
      build(visual: true),
      enter: enter ?? VimChatKey.enter.key,
      stop: stops,
    );
  }

  /// The actions' own keys here ([VimAction.defaults]): the Mac's, or
  /// those where Control is the command key.
  static VimKeyTable get defaults => switch (commandKey) {
    CommandKey.meta => _mac,
    CommandKey.control => _control,
  };

  static final _mac = VimKeyTable.of(const {}, command: CommandKey.meta);
  static final _control = VimKeyTable.of(const {}, command: CommandKey.control);

  final _ModeKeys _normal;
  final _ModeKeys _visual;

  /// The key that starts Normal mode: `Esc` or Control with a letter.
  final String enter;

  /// The key that stops the chat's turn: Control with a letter.
  final String stop;

  _ModeKeys _in({required bool visual}) => visual ? _visual : _normal;

  /// What [key] does alone in Visual ([visual]) or Normal.
  VimAction? single(String key, {required bool visual}) =>
      _in(visual: visual).one[key];

  /// Whether [key] begins a two-key binding there.
  bool begins(String key, {required bool visual}) =>
      _in(visual: visual).two.containsKey(key);

  /// What [key] does after [first] there.
  VimAction? after(String first, String key, {required bool visual}) =>
      _in(visual: visual).two[first]?[key];

  /// [a]'s keys there as written together (`r`, `gg`, `Ctrl+D`), for a
  /// hint to show; null where it has none.
  String? keysOf(VimAction a, {required bool visual}) =>
      _in(visual: visual).named[a];

  /// Whether any binding of either mode has [key], first or second: the
  /// mode takes such a Control key before the app's shortcut with it.
  bool binds(String key) =>
      _normal.used.contains(key) || _visual.used.contains(key);
}

/// Whether [key] is a digit that starts a count.
bool _counts(String key) =>
    key.length == 1 && key.codeUnitAt(0) >= 0x31 && key.codeUnitAt(0) <= 0x39;

/// What a press read ([VimReader.read]).
sealed class VimRead {
  const new();
}

/// More keys to come: a count, a binding's first key, or an action's
/// character.
final class VimWaits extends VimRead {
  const new();
}

/// A key with no meaning there; what was pending goes.
final class VimUnknown extends VimRead {
  const new();
}

/// Esc letting go of what was pending.
final class VimDropped extends VimRead {
  const new();
}

/// An action to do, with its count, if one was typed, and its character,
/// if it takes one.
final class VimRun extends VimRead {
  const new(this.action, {this.count, this.char});

  final VimAction action;
  final int? count;
  final String? char;
}

/// The keys pressed so far towards an action: a count (`3`), a two-key
/// binding's first key (`g`), an action waiting for its character (`f`,
/// `i`). One press is a few map lookups.
class VimReader {
  String _count = '';
  final _keys = <String>[];
  VimAction? _waits;

  /// Whether nothing is pending.
  bool get idle => _count.isEmpty && _keys.isEmpty;

  /// Whether what is pending is a count alone.
  bool get counting => _count.isNotEmpty && _keys.isEmpty;

  /// What is pending: the count typed (`3`) and the keys towards an
  /// action (`g`, `f`), by their names in a binding.
  ({String count, List<String> keys}) get pending =>
      (count: _count, keys: List.unmodifiable(_keys));

  /// Lets go of what is pending.
  void clear() {
    _count = '';
    _keys.clear();
    _waits = null;
  }

  /// [key], pressed in Visual ([visual]) or Normal, read with [table]. A
  /// digit starts or goes on with a count (0 only goes on with one; a
  /// count past four digits takes no more); Esc lets go of what is
  /// pending; an action that takes a character waits for it, Esc or a
  /// key that types none letting it go.
  VimRead read(VimKeyTable table, VimToken key, {required bool visual}) {
    if (_waits case final a?) {
      final count = _number;
      clear();
      if (key.key == vimEsc) return const VimDropped();
      final c = key.char;
      if (c == null || c.isEmpty || c.codeUnitAt(0) < 0x20) {
        return const VimUnknown();
      }
      return VimRun(a, count: count, char: c);
    }
    if (_keys.isEmpty && (_counts(key.key) || key.key == '0' && !idle)) {
      if (_count.length < 4) _count += key.key;
      return const VimWaits();
    }
    if (key.key == vimEsc && !idle) {
      clear();
      return const VimDropped();
    }
    final VimAction? a;
    if (_keys.isEmpty) {
      if (table.begins(key.key, visual: visual)) {
        _keys.add(key.key);
        return const VimWaits();
      }
      a = table.single(key.key, visual: visual);
    } else {
      a = table.after(_keys.first, key.key, visual: visual);
    }
    if (a == null) {
      clear();
      return const VimUnknown();
    }
    if (a.takes) {
      _keys.add(key.key);
      _waits = a;
      return const VimWaits();
    }
    final run = VimRun(a, count: _number);
    clear();
    return run;
  }

  /// What [key] held down does again: an action that repeats, alone,
  /// with nothing pending.
  VimAction? held(VimKeyTable table, String key, {required bool visual}) {
    if (!idle) return null;
    final a = table.single(key, visual: visual);
    return a != null && a.repeats ? a : null;
  }

  int? get _number => _count.isEmpty ? null : int.parse(_count);
}
