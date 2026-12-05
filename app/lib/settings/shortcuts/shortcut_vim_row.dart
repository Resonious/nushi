import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/services.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/widgets.dart' show confirm;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/keys/vim_key_names.dart';
import 'package:nushi/keys/vim_key_rules.dart';
import 'package:nushi/settings/shortcuts/shortcut_field.dart';
import 'package:nushi/settings/shortcuts/shortcut_row.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';
import 'package:nushi/transcript/vim/transcript_vim_keys.dart' show vimKeyName;

// Settings › Keyboard shortcuts' Vim keys group (ADR 0157): a row per
// binding that changes as the app's do (ADR 0146), its cap taking one key
// or two in turn, and the group's Reset all.

/// How long a row waits for a second key before it takes the first alone.
// design: how long a state shows, not motion
const vimSecondKeyWithin = Duration(seconds: 1);

/// The Vim keys group's rows' focus, which outlives a row a search hides,
/// and its Reset all; the page makes one and disposes of it.
class VimKeyRows {
  new({required this.keyboard, required this.worked});

  /// Whether the keyboard moved last ([ShortcutField.keyboard]).
  final ValueListenable<bool> keyboard;

  /// A row was worked on (listening, a key taken, refused, reset): the
  /// page keeps it while a search leaves it out, by `vim` and its name.
  final ValueChanged<String> worked;

  final _fields = <String, FocusNode>{};

  FocusNode _field(String id) =>
      _fields.putIfAbsent(id, () => FocusNode(debugLabel: 'vim-key-$id'));

  /// Binding [id]'s row, its cap in the group's [lane].
  Widget row(String id, double lane) => VimKeyRow(
    id,
    key: ValueKey('vim-row-$id'),
    lane: lane,
    focusNode: _field(id),
    keyboard: keyboard,
    onWorked: () => worked('vim $id'),
  );

  /// The group's Reset all: off rather than gone while nothing is chosen,
  /// so it never moves; after it, the first row's cap has the focus.
  Widget resetAll(BuildContext context) => Button(
    key: const ValueKey('vim-keys-reset-all'),
    label: 'Reset all',
    kind: ButtonKind.quiet,
    onPressed: anyVimKeysChosen
        ? () async {
            final yes = await confirm(
              context,
              'Reset all Vim keys?',
              'Every Vim key goes back to its default.',
              'Reset all',
              destructive: true,
            );
            if (!yes) return;
            resetAllVimKeys();
            _field(vimBindingIds.first).requestFocus();
          }
        : null,
  );

  void dispose() {
    for (final f in _fields.values) {
      f.dispose();
    }
  }
}

/// A Vim keys binding's row (ADR 0157), as the app's bindings' rows are
/// (ADR 0146): its name, its keys on a cap that listens when the row is
/// pressed, Reset while it differs from its default and No key for an
/// action. An action takes one key or two in turn: after the first the
/// cap shows it and waits for a second, taking the first alone on ⏎ or
/// after [vimSecondKeyWithin]; the enter and stop keys take one. Keys
/// are saved at once, or refused with why on a line under the name;
/// Esc while it listens changes nothing. A saved choice the bindings
/// couldn't use (a hand edit) says so.
class VimKeyRow extends StatefulWidget {
  const new(
    this.id, {
    required this.lane,
    required this.focusNode,
    required this.keyboard,
    required this.onWorked,
    super.key,
  });

  final String id;
  final double lane;
  final FocusNode focusNode;
  final ValueListenable<bool> keyboard;
  final VoidCallback onWorked;

  @override
  State<VimKeyRow> createState() => _VimKeyRowState();
}

class _VimKeyRowState extends State<VimKeyRow> {
  final _cap = GlobalKey<ShortcutFieldState>();

  /// A first key pressed, waiting for a second.
  String? _first;
  Timer? _wait;

  /// Why the keys last pressed were refused.
  String? _refused;

  String get _id => widget.id;

  /// Whether it takes two keys in turn: an action's row.
  bool get _two => !VimChatKey.values.asNameMap().containsKey(_id);

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _started() {
    widget.onWorked();
    setState(() {
      _first = null;
      _refused = null;
    });
  }

  /// [e] pressed while the cap listens: whether it listens on.
  bool _press(KeyEvent e) {
    final name = vimKeyName(e);
    final enter =
        e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (_first case final first?) {
      _wait?.cancel();
      _first = null;
      _propose(enter || name == null ? [first] : [first, name]);
      return false;
    }
    if (name == null) {
      setState(() => _refused = "This key can't be used");
      return false;
    }
    if (!_two) {
      _propose([name]);
      return false;
    }
    setState(() => _first = name);
    _wait = Timer(vimSecondKeyWithin, () {
      final first = _first;
      if (first == null || !mounted) return;
      _first = null;
      _cap.currentState?.stop();
      _propose([first]);
    });
    return true;
  }

  /// The cap stopped listening: a first key waiting goes, nothing saved.
  void _ended() {
    _wait?.cancel();
    if (_first != null && mounted) setState(() => _first = null);
  }

  /// [keys] for the binding: saved, unless refused; the keys it works
  /// with now are never refused.
  void _propose(List<String> keys) {
    widget.onWorked();
    final why = listEquals(keys, vimWorkingKeys(_id))
        ? null
        : vimRefusal(_id, keys);
    setState(() => _refused = why);
    if (why == null) chooseVimKeys(_id, keys);
  }

  void _cancel() {
    setState(() => _refused = null);
    widget.focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    final keys = vimWorkingKeys(_id);
    final chosen = vimKeysChosen(_id);
    final defaults = vimDefaultKeys(_id);
    final first = _first;
    final (String? line, Color color) = switch ((_refused, first)) {
      (final why?, _) => (why, t.crashed),
      (_, final f?) => (
        'A second key, or a pause for ${vimKeyText(f)} alone',
        t.textMuted,
      ),
      _ => (vimUnusedChoice(_id), t.needs),
    };
    final row = ShortcutRow(
      label: vimBindingName(_id),
      lane: widget.lane,
      onTap: () => _cap.currentState?.listen(),
      reset: chosen
          ? IconTap(
              Icons.restart_alt,
              key: ValueKey('vim-reset-$_id'),
              tooltip: defaults.isEmpty
                  ? 'Back to no key'
                  : 'Back to ${vimKeysText(defaults)}',
              onTap: () {
                _propose(defaults);
                widget.focusNode.requestFocus();
              },
            )
          : null,
      clear: _two && keys.isNotEmpty
          ? IconTap(
              Icons.close,
              key: ValueKey('vim-clear-$_id'),
              tooltip: 'No key',
              onTap: () {
                _propose(const []);
                widget.focusNode.requestFocus();
              },
            )
          : null,
      line: line,
      lineColor: color,
      cap: KeyedSubtree(
        key: ValueKey('vim-key-$_id'),
        child: ShortcutField(
          key: _cap,
          label: vimKeysText(keys),
          typed: first == null ? '' : vimKeyText(first),
          chosen: chosen,
          hint: _refused == null,
          keyboard: widget.keyboard,
          focusNode: widget.focusNode,
          onPress: _press,
          onStart: _started,
          onEnd: _ended,
        ),
      ),
    );
    // Esc drops a refusal, not Settings; always there, so the row keeps
    // its state as one comes and goes.
    return CallbackShortcuts(
      bindings: {
        if (_refused != null)
          const SingleActivator(LogicalKeyboardKey.escape): _cancel,
      },
      child: row,
    );
  }
}

/// The group's title, by which the page finds it.
const vimKeysGroup = 'Vim mode';
