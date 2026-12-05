part of 'settings_shortcuts.dart';

/// A binding's row of the page: its name, its key's cap, Reset and No
/// key, its second key, and a line for a clash offered, a refusal, why a
/// saved key isn't used or a note, with Take it and Cancel.
extension _Row on _ShortcutsSectionState {
  Widget _row(BuildContext context, Cmd key, double lane) {
    final t = NushiTheme.of(context).t;
    final id = key.id!;
    final r = resolved(id);
    final pending = _pending?.key.id == id ? _pending : null;
    final refused = _refused?.key.id == id ? _refused : null;
    void cancel() => _done(key);
    final (String? line, Color? color) = switch ((pending, refused)) {
      // The cap still shows the row's key: the line names the one pressed.
      (final p?, _) when p.alias => (
        "${keyLabel(p.chosen)} is ${bindingName(p.holder)}'s second key",
        t.needs,
      ),
      (final p?, _) => (
        '${bindingName(p.holder)} has ${keyLabel(p.chosen)}',
        t.needs,
      ),
      (_, final f?) => (_refusedLine(f), t.crashed),
      _ when r.issue != null => (r.issue, t.needs),
      _ => (r.chosen && r.key != null ? note(r.key!) : null, null),
    };
    final second = secondKeyOf(key);
    final secondKeys = second == null ? '' : keyLabel(second);
    final row = ShortcutRow(
      key: ValueKey('shortcut-row-$id'),
      label: bindingName(key),
      lane: lane,
      onTap: () => _cap(key).currentState?.listen(),
      // Gone once it stops working: the action has a chosen key, or
      // another holds it.
      second: secondKeys.isEmpty ? null : secondKeys,
      secondKey: ValueKey('shortcut-second-$id'),
      secondTooltip:
          'Second key: works while ${bindingName(key)} keeps its default key',
      // Saved, or its default another binding's chosen key holds: Reset
      // offers to take it back.
      reset: r.stored != null || (!r.chosen && r.key == null)
          ? IconTap(
              Icons.restart_alt,
              key: ValueKey('shortcut-reset-$id'),
              tooltip: 'Back to ${keyLabel(key.standard)}',
              onTap: () => _reset(key),
            )
          : null,
      // None while a clash is offered: beside Take it and Cancel it would
      // read as a third way to dismiss it.
      clear: r.key != null && pending == null
          ? IconTap(
              Icons.close,
              key: ValueKey('shortcut-clear-$id'),
              tooltip: 'No key',
              onTap: () => _clear(key),
            )
          : null,
      line: line,
      lineColor: color,
      lineEnd: [
        if (pending != null) ...[
          Button(
            key: ValueKey('shortcut-take-$id'),
            label: 'Take it',
            kind: ButtonKind.primary,
            onPressed: () => _take(pending),
          ),
          Button(
            key: ValueKey('shortcut-cancel-$id'),
            label: 'Cancel',
            kind: ButtonKind.quiet,
            focusNode: _cancel,
            onPressed: cancel,
          ),
        ],
      ],
      cap: KeyedSubtree(
        key: ValueKey('shortcut-key-$id'),
        child: ShortcutField(
          key: _cap(key),
          label: keyLabel(key),
          chosen: r.chosen,
          hint: pending == null && refused == null,
          keyboard: _keyboard,
          focusNode: _field(key),
          onKey: (k) => _propose(key, k),
          onStart: () => _listening(id),
        ),
      ),
    );
    // Esc drops a clash or a refusal, not Settings. Always there, empty or
    // not, so the row keeps its state as one comes and goes.
    return CallbackShortcuts(
      bindings: {
        if (pending != null || refused != null)
          const SingleActivator(LogicalKeyboardKey.escape): cancel,
      },
      child: row,
    );
  }
}

/// A refusal's line: the key pressed and why, unless the reason names it
/// (a fixed key's: "⌘1 opens a chat").
String _refusedLine(_Refused f) {
  final label = keyLabel(f.pressed);
  return f.reason.startsWith(label) ? f.reason : '$label: ${f.reason}';
}
