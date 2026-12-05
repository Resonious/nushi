import 'package:flutter/foundation.dart' show listEquals;
import 'package:nushi/keys/key_choice.dart'
    show bindingName, rebindable, sameKey;
import 'package:nushi/keys/key_rules.dart' show refusal;
import 'package:nushi/keys/keys.dart' show commandKey;
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/keys/vim_key_names.dart';
import 'package:nushi/native/conventions.dart' show CommandKey;
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';
import 'package:nushi/transcript/vim/transcript_vim_table.dart' show vimEsc;

// Which keys a Vim keys binding may have in Settings › Keyboard shortcuts
// (ADR 0157), and why not the rest: inside the mode no two actions of one
// mode share keys, and none has a one-key binding that is another's first
// key; the stop key passes through the mode, so no action has it; the
// enter and stop keys are pressed in the message box, so neither types a
// character, and neither is a key the app or a text field keeps.

/// Why binding [id] can't be held with [keys] (one or two, as
/// `vimKeyName` names them); null when it can, or for none. A binding's
/// own default keys are allowed back but where another binding has them
/// now.
String? vimRefusal(String id, List<String> keys) {
  if (keys.isEmpty) return null;
  final own = vimDefaultKeys(id);
  final text = vimKeysText(keys);
  return switch (VimChatKey.values.asNameMap()[id]) {
    VimChatKey.enter => _enter(keys.single, own: own.single),
    VimChatKey.stop => _stop(keys.single, own: own.single),
    null => switch (VimAction.values.asNameMap()[id]) {
      final a? => _kind(keys, own) ?? _clash(a, keys, text),
      null => null,
    },
  };
}

/// Why the enter key can't be [k].
String? _enter(String k, {required String own}) {
  final text = vimKeyText(k);
  if (vimChord(k) == null) return '$text would type in the message box';
  if (k != own) {
    if (_appKeeps(k) case final why?) return why;
  }
  if (k == vimKeyTable.stop) return '$text stops the turn';
  return null;
}

/// Why the stop key can't be [k].
String? _stop(String k, {required String own}) {
  final text = vimKeyText(k);
  if (vimChord(k) == null || k == vimEsc) {
    return '$text: hold Control with a letter';
  }
  if (k != own) {
    if (_appKeeps(k) case final why?) return why;
  }
  if (k == vimKeyTable.enter) return '$text starts Normal mode';
  for (final a in VimAction.values) {
    if (vimKeysOf(a.name).contains(k)) {
      return "$text is ${vimBindingName(a.name)}'s";
    }
  }
  return null;
}

/// Why an action can't have [keys] whatever the others have: Esc but
/// alone on a binding it is the default of ([vimEscFits]), a digit that
/// starts a count first, the stop key, and Control with a letter the app
/// keeps where Control is the command key (but [own]'s).
String? _kind(List<String> keys, List<String> own) {
  if (!vimEscFits(keys, own)) return 'Esc lets go of a key pressed before';
  for (final (i, k) in keys.indexed) {
    final text = vimKeyText(k);
    if (i == 0 && RegExp('^[1-9]').hasMatch(k)) {
      return '$text: 1 to 9 start a count';
    }
    if (k == vimKeyTable.stop) return '$text stops the turn';
    if (k != vimEsc &&
        vimChord(k) != null &&
        commandKey == CommandKey.control &&
        !own.contains(k)) {
      if (_appKeeps(k) case final why?) return why;
    }
  }
  return null;
}

/// Why [a] can't have [keys] (written [text]) beside another action of a
/// mode it works in: the same keys, a one-key binding another's two-key
/// one begins with, or two keys that begin with another's one.
String? _clash(VimAction a, List<String> keys, String text) {
  for (final b in VimAction.values) {
    if (b == a || !a.meets(b)) continue;
    final theirs = vimKeysOf(b.name);
    if (theirs.isEmpty) continue;
    final name = vimBindingName(b.name);
    final written = vimKeysText(theirs);
    if (listEquals(theirs, keys)) return "$text is $name's";
    if (keys.length == 1 && theirs.length == 2 && theirs.first == keys.first) {
      return "$text begins $name's $written";
    }
    if (keys.length == 2 && theirs.length == 1 && theirs.first == keys.first) {
      return "$written is $name's, so it can't begin two keys";
    }
  }
  return null;
}

/// Why Control with a letter [k] is the app's: a binding has it now, or
/// Settings › Keyboard shortcuts would refuse it to one (a text field's,
/// the system's, the input method's, a fixed key).
String? _appKeeps(String k) {
  final chord = vimChord(k)!;
  final text = vimKeyText(k);
  for (final b in rebindable) {
    if (b.single case final s? when sameKey(s, chord)) {
      return "$text is ${bindingName(b)}'s";
    }
  }
  return switch (refusal(chord)) {
    final why? when why.startsWith(text) => why,
    final why? => '$text: $why',
    null => null,
  };
}

/// The keys binding [id] works with now, as its row and the pill show
/// them: those the table placed ([vimShownKeys]), but none for an
/// action's chosen keys of a kind it can't have that the table can't
/// tell (a hand edit: where Control is the command key, Control with a
/// letter the app keeps, which the mode passes on to the app).
List<String> vimWorkingKeys(String id) {
  final keys = vimShownKeys(id);
  final a = VimAction.values.asNameMap()[id];
  if (a == null || !vimKeysChosen(id)) return keys;
  if (!listEquals(keys, vimKeysOf(id))) return keys;
  return _kind(keys, vimDefaultKeys(id)) == null ? keys : const [];
}

/// Why binding [id]'s keys aren't used, its row says: chosen ones that
/// clash or are of a kind it can't have (a hand edit), or a default a key
/// chosen for another binding took since (a later release's default);
/// null when they are used, or it has none.
String? vimUnusedChoice(String id) {
  final keys = vimKeysOf(id);
  if (keys.isEmpty || listEquals(vimWorkingKeys(id), keys)) return null;
  final why = vimRefusal(id, keys);
  if (!vimKeysChosen(id)) return why == null ? null : 'Not used: $why';
  final text = vimKeysText(keys);
  return why == null ? "Your $text isn't used" : "Your $text isn't used: $why";
}
