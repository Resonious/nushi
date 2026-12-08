import 'dart:math' show max;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:nushi/actions/app_actions.dart' show secondKeys;
import 'package:nushi/controls/controls.dart';
import 'package:nushi/editor/sumi_keys.dart' show commentKey, goToLineKey;
import 'package:nushi/keys/key_choice.dart';
import 'package:nushi/keys/key_rules.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/keys/vim_key_names.dart';
import 'package:nushi/keys/vim_key_rules.dart' show vimWorkingKeys;
import 'package:nushi/native/conventions.dart' show CommandKey;
import 'package:nushi/settings/settings.dart' show newEditorOn, vimKeysOn;
import 'package:nushi/settings/shortcuts/shortcut_row.dart';
import 'package:nushi/settings/shortcuts/shortcut_vim_row.dart'
    show vimKeysGroup;

// Settings › Keyboard shortcuts' list (ADR 0146): its groups and rows in
// the page's order, the keys a search finds each by, and the fixed keys'
// rows; the Vim keys' (ADR 0157) while that setting is on.

/// A row of the page: a binding's, which can change, a Vim keys
/// binding's (`vim`, its name), or a fixed key's, its keys as the page
/// shows them, and the keys a search matches it by (a binding's own and
/// its second key).
typedef ShortcutEntry = ({
  String label,
  Cmd? binding,
  String? vim,
  String keys,
  List<SingleActivator> match,
});

/// A group of the page's rows, as a `SettingsGroup` shows it.
typedef ShortcutGroup = ({
  String title,
  String? about,
  List<ShortcutEntry> rows,
});

/// Every group and its rows, in the page's order: the menus' groups, then
/// the fixed keys, then the Vim keys' while that setting is on.
List<ShortcutGroup> shortcutGroupsShown() => [
  for (final (name, keys) in shortcutGroups)
    (
      title: name,
      about: null,
      rows: [
        for (final k in keys)
          if (newEditorOn || !_newEditorKeys.contains(k))
            (
              label: bindingName(k),
              binding: k,
              vim: null,
              keys: keyLabel(k),
              match: [?k.single, ?secondKeyOf(k)?.single],
            ),
      ],
    ),
  (
    title: 'Fixed',
    about: "These keys can't be changed",
    rows: [
      for (final f in fixedKeys())
        // Stop's key is the Vim keys group's to change while it is on.
        if (!vimKeysOn || f.label != 'Stop')
          (
            label: f.label,
            binding: null,
            vim: null,
            keys: f.shown,
            match: f.keys,
          ),
    ],
  ),
  if (vimKeysOn)
    (
      title: vimKeysGroup,
      about: 'In the transcript, after $vimEnterText in the message box',
      rows: _vimRows(),
    ),
];

/// The transcript's Vim keys (ADR 0157), listed only while the setting
/// is on: a row for each binding, which changes (`VimKeyRow`), written as
/// Vim writes keys (`j`, `G`, `gg`), then the keys that stay, the arrows,
/// the page keys, Enter toggling a fold, counts, the copy keys, the text
/// objects' second keys and Esc letting go of a pending key.
List<ShortcutEntry> _vimRows() {
  ShortcutEntry fixed(String label, String keys, List<SingleActivator> m) =>
      (label: label, binding: null, vim: null, keys: keys, match: m);
  SingleActivator k(LogicalKeyboardKey key) => SingleActivator(key);
  final arrows = [
    k(LogicalKeyboardKey.arrowLeft),
    k(LogicalKeyboardKey.arrowDown),
    k(LogicalKeyboardKey.arrowUp),
    k(LogicalKeyboardKey.arrowRight),
  ];
  final pages = [k(LogicalKeyboardKey.pageDown), k(LogicalKeyboardKey.pageUp)];
  final enter = k(LogicalKeyboardKey.enter);
  SingleActivator copying({bool shift = false}) => SingleActivator(
    LogicalKeyboardKey.keyC,
    meta: commandKey == CommandKey.meta,
    control: commandKey == CommandKey.control,
    shift: shift,
  );
  final copy = copying();
  final other = copying(shift: true);
  String shown(List<SingleActivator> keys) =>
      [for (final a in keys) keyLabel(a)].join(' ');
  return [
    for (final id in vimBindingIds)
      if (vimWorkingKeys(id) case final keys)
        (
          label: vimBindingName(id),
          binding: null,
          vim: id,
          keys: vimKeysText(keys),
          match: [for (final key in keys) ?_vimMatch(key)],
        ),
    fixed('Left, down, up, right', shown(arrows), arrows),
    fixed('A view down, up', shown(pages), pages),
    fixed('Toggle fold', keyLabel(enter), [enter]),
    fixed('Count a motion', '1–9', const []),
    fixed('Copy the selection', keyLabel(copy), [copy]),
    fixed('Copy in the other form', keyLabel(other), [other]),
    fixed('Object: word, big word, block', 'w W p', const []),
    fixed('Object: quoted text', '" \' `', const []),
    fixed('Object: bracketed text', '( ) [ ] { } < >', const []),
    fixed('Let go of a pending key', 'Esc', [k(LogicalKeyboardKey.escape)]),
  ];
}

/// A Vim key (`vimKeyName`'s) as a key a search finds it by: a letter's
/// with Shift for a capital, Control with a letter, Esc, another
/// character's own; null for one with none.
SingleActivator? _vimMatch(String key) {
  if (vimChord(key) case final chord?) return chord;
  if (key.runes.length != 1) return null;
  final lower = key.toLowerCase();
  final k = LogicalKeyboardKey(lower.runes.single);
  if (!isPrintable(k)) return null;
  return SingleActivator(k, shift: lower != key);
}

/// The new code editor's own keys, which do nothing with its switch off
/// (re_editor binds neither), so listed only while it is on (spec C.1.6).
const List<Cmd> _newEditorKeys = [commentKey, goToLineKey];

/// The key bound beside [key]'s own (Chrome's tab keys, ⇧⌘P for the
/// palette), shown in its row. It can't be changed: it goes when the
/// action gets a chosen key or another binding takes it (ADR 0146), and
/// then reads '' and isn't shown. ⇧⌘} and ⇧⌘{ are the same keys as a
/// keyboard may report them, so not shown apart.
Cmd? secondKeyOf(Cmd key) =>
    secondKeys.where((a) => a.aliasOf == key.id).firstOrNull;

/// A key the page lists but doesn't let change: its [label] and [keys]
/// on a quiet cap where a binding's would be, with no hover, hand or
/// focus.
class FixedShortcutRow extends StatelessWidget {
  const new({
    required this.label,
    required this.keys,
    super.key,
    this.lane = 0,
  });

  final String label;
  final String keys;

  /// The group's caps' room ([ShortcutRow.lane]).
  final double lane;

  @override
  Widget build(BuildContext context) => ShortcutRow(
    key: ValueKey('shortcut-fixed-$label'),
    label: label,
    slots: false,
    lane: lane,
    cap: KeyCapButton(keys),
  );
}

/// The room [g]'s caps take, its widest's ([ShortcutRow.lane]), measured
/// in [context], whatever a search shows of it.
double shortcutLane(BuildContext context, ShortcutGroup g) => [
  for (final e in g.rows)
    KeyCapButton.widthOf(context, switch (e.binding) {
      final b? => keyLabel(b),
      null => e.keys,
    }),
].fold(KeyCapButton.minWidth, max);
