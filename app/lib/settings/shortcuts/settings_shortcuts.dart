import 'dart:async';

import 'package:flutter/services.dart';
import 'package:nushi/actions/app_actions.dart' show secondKeys;
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/key_choice.dart';
import 'package:nushi/keys/key_rules.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/keys/vim_bindings.dart'
    show anyVimKeysChosen, resetAllVimKeys;
import 'package:nushi/settings/settings.dart';
import 'package:nushi/settings/settings_rows.dart';
import 'package:nushi/settings/shortcuts/shortcut_field.dart';
import 'package:nushi/settings/shortcuts/shortcut_list.dart';
import 'package:nushi/settings/shortcuts/shortcut_row.dart';
import 'package:nushi/settings/shortcuts/shortcut_search.dart';
import 'package:nushi/settings/shortcuts/shortcut_vim_row.dart';
import 'package:nushi/theme/theme.dart';

part 'settings_shortcuts_row.dart';

// Settings › Keyboard shortcuts (ADR 0146): every key the user may
// change, by the menus' groups, one line each as desktop apps' keymaps
// are: its name, its key as a cap that records a new one, Reset and No
// key beside it, and an action's second key in its row; a clash offered
// to take, a key the system or a field owns refused with why, on a line
// under the name; and the keys that stay as they are, read-only at the
// end, so the page is a cheat sheet too. A search over it, kept in view
// as the list scrolls, narrows it by name or key.

/// A key another binding holds, waiting on Take it or Cancel; alias:
/// it's the holder's second key, which goes once the key's binding has
/// it.
typedef _Pending = ({Cmd key, SingleActivator chosen, Cmd holder, bool alias});

/// A binding's row that refused the key pressed, and why.
typedef _Refused = ({Cmd key, SingleActivator pressed, String reason});

/// Settings › Keyboard shortcuts.
class ShortcutsSection extends StatefulWidget {
  const new({super.key});

  @override
  State<ShortcutsSection> createState() => _ShortcutsSectionState();
}

class _ShortcutsSectionState extends State<ShortcutsSection> {
  _Pending? _pending;
  _Refused? _refused;
  final _fields = <String, FocusNode>{};
  final _caps = <String, GlobalKey<ShortcutFieldState>>{};
  final _cancel = FocusNode(debugLabel: 'shortcut-cancel');
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'shortcuts-search');
  String _query = '';

  /// The row last worked on (listening, a key recorded, cleared or
  /// reset): it stays in a search's list until the search changes, so it
  /// never goes from under the user.
  String? _kept;

  /// Whether the keyboard moved last, not the pointer.
  final _keyboard = KeyboardMovedLast();

  late final _vim = VimKeyRows(
    keyboard: _keyboard,
    worked: (id) => setState(() => _kept = id),
  );

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      if (_search.text == _query) return; // the caret moved
      setState(() {
        _query = _search.text;
        _kept = null;
      });
    });
  }

  @override
  void dispose() {
    _keyboard.dispose();
    _vim.dispose();
    _search.dispose();
    _searchFocus.dispose();
    for (final f in _fields.values) {
      f.dispose();
    }
    _cancel.dispose();
    super.dispose();
  }

  FocusNode _field(Cmd key) => _fields.putIfAbsent(
    key.id!,
    () => FocusNode(debugLabel: 'shortcut-${key.id}'),
  );

  /// [key]'s cap, so a click on its row makes it listen.
  GlobalKey<ShortcutFieldState> _cap(Cmd key) =>
      _caps.putIfAbsent(key.id!, GlobalKey<ShortcutFieldState>.new);

  /// Drops a clash or a refusal; [key]'s field gets the focus back, so a
  /// keyboard user keeps their row when the button they pressed goes.
  void _done(Cmd key) {
    setState(() {
      _pending = null;
      _refused = null;
      _kept = key.id;
    });
    _field(key).requestFocus();
  }

  /// The binding other than [key] whose key is [k] now.
  Cmd? _holder(Cmd key, SingleActivator k) {
    for (final b in rebindable) {
      if (b.id == key.id) continue;
      if (b.single case final a? when sameKey(a, k)) return b;
    }
    return null;
  }

  /// The binding other than [key] whose second key, bound now, is [k].
  Cmd? _aliasHolder(Cmd key, SingleActivator k) {
    for (final a in secondKeys) {
      if (a.aliasOf == key.id) continue; // its own: no clash
      if (a.single case final s? when oneKey(s, k)) {
        return rebindable.firstWhere((b) => b.id == a.aliasOf);
      }
    }
    return null;
  }

  void _pend(Cmd key, SingleActivator k, Cmd holder, {required bool alias}) {
    setState(
      () => _pending = (key: key, chosen: k, holder: holder, alias: alias),
    );
    // Take it clears another binding: the keyboard lands on Cancel.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pending != null) _cancel.requestFocus();
    });
  }

  void _refuse(Cmd key, SingleActivator pressed, String reason) =>
      setState(() => _refused = (key: key, pressed: pressed, reason: reason));

  /// What [k], recorded on [key]'s row (or its default, by Reset), does:
  /// nothing is changed behind the user's back.
  void _propose(Cmd key, SingleActivator k) {
    setState(() {
      _pending = null;
      _refused = null;
      _kept = key.id;
    });
    // Its own default: back to it, unless another binding has it now.
    if (sameKey(k, key.standard)) {
      if (_holder(key, k) case final h?) return _pend(key, k, h, alias: false);
      if (_aliasHolder(key, k) case final h?) {
        return _pend(key, k, h, alias: true);
      }
      if (resolved(key.id!).stored != null) resetKey(key);
      return;
    }
    if (refusal(k, own: key) case final why?) return _refuse(key, k, why);
    if (key.single case final now? when sameKey(now, k)) return;
    if (_holder(key, k) case final h?) return _pend(key, k, h, alias: false);
    if (_aliasHolder(key, k) case final h?) {
      return _pend(key, k, h, alias: true);
    }
    chooseKey(key, k);
  }

  void _take(_Pending p) {
    if (p.alias) {
      chooseKey(p.key, p.chosen); // the second key goes by itself
    } else {
      takeKey(p.key, p.chosen, p.holder);
    }
    _done(p.key);
  }

  void _clear(Cmd key) {
    chooseKey(key, null);
    _done(key);
  }

  void _reset(Cmd key) {
    _propose(key, key.standard);
    _field(key).requestFocus();
  }

  Future<void> _resetAll() async {
    final yes = await confirm(
      context,
      'Reset all keys?',
      'Every key goes back to its default.',
      'Reset all',
      destructive: true,
    );
    if (!yes || !mounted) return;
    resetAllKeys();
    if (vimKeysOn) resetAllVimKeys();
    // The button goes off, which would leave the keyboard nowhere: the
    // first row's field gets it (the first a search shows), or the search
    // when it shows none that can change (no row joins the list).
    final rows = [
      for (final g in shortcutGroupsShown())
        for (final e in g.rows)
          if (e.binding case final b? when _shows(g, e)) b,
    ];
    if (rows.firstOrNull case final first?) return _done(first);
    setState(() {
      _pending = null;
      _refused = null;
    });
    _searchFocus.requestFocus();
  }

  /// [id]'s cap began listening: a clash or a refusal goes, and the row
  /// is the one worked on.
  void _listening(String id) => setState(() {
    _pending = null;
    _refused = null;
    _kept = id;
  });

  // The Vim keys' group comes and goes with its setting, and shows their
  // keys as bound.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([vimKeys, vimBindings]),
    builder: (context, _) =>
        ValueListenableBuilder(valueListenable: shortcutKeys, builder: _page),
  );

  Widget _page(BuildContext context, Map<String, String> saved, Widget? _) {
    final groups = [
      for (final g in shortcutGroupsShown())
        if (g.rows.where((e) => _shows(g, e)).toList() case final rows
            when rows.isNotEmpty)
          (group: g, rows: rows),
    ];
    final theme = NushiTheme.of(context);
    return SettingsPage(
      title: 'Keyboard shortcuts',
      actions: [
        // Off rather than gone, so it never moves.
        Button(
          key: const ValueKey('shortcuts-reset-all'),
          label: 'Reset all to defaults',
          onPressed:
              rebindable.any((b) => saved.containsKey(b.id)) ||
                  vimKeysOn && anyVimKeysChosen
              ? _resetAll
              : null,
        ),
      ],
      head: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: ShortcutSearchField(
          controller: _search,
          focusNode: _searchFocus,
        ),
      ),
      children: [
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(
              'Nothing matches',
              key: const ValueKey('shortcuts-none'),
              style: theme.ui(theme.t.textMuted),
            ),
          ),
        for (final (:group, :rows) in groups)
          if (shortcutLane(context, group) case final lane)
            SettingsGroup(
              title: group.title,
              about: group.about,
              actions: [
                if (group.title == vimKeysGroup) _vim.resetAll(context),
              ],
              children: [
                for (final e in rows)
                  if (e.binding case final b?)
                    _row(context, b, lane)
                  else if (e.vim case final id?)
                    _vim.row(id, lane)
                  else
                    FixedShortcutRow(label: e.label, keys: e.keys, lane: lane),
              ],
            ),
      ],
    );
  }

  /// Whether [e]'s row in [g] shows: it matches the search, or it's the
  /// row being worked on (in a clash, refused, or last listened on), which
  /// stays while the search leaves it out.
  bool _shows(ShortcutGroup g, ShortcutEntry e) {
    final id =
        e.binding?.id ??
        switch (e.vim) {
          final v? => 'vim $v',
          null => null,
        };
    if (id != null &&
        (id == _kept || id == _pending?.key.id || id == _refused?.key.id)) {
      return true;
    }
    return shortcutMatches(
      _query,
      name: e.label,
      group: g.title,
      keys: e.match,
      written: e.vim == null ? null : e.keys,
    );
  }
}
