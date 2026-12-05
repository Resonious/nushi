// The gallery's busy sheet: every control that can wait on its press's
// call, at rest and busy side by side (ADR 0153), the busy look forced
// with `ShowLook`. `gallery_test.dart` keeps it as goldens, and
// `press_busy_render_test.dart` draws it wide and narrow for a person to
// look at.
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/phone/ui.dart';
import 'package:nushi/theme/theme.dart';

void _tap() {}

/// [control] at rest and busy, under [label], each in a [cell] wide box.
Widget busyRow(String label, Widget Function() control, {double cell = 220}) {
  Widget at({required bool busy}) => SizedBox(
    width: cell,
    child: Align(
      alignment: Alignment.centerLeft,
      child: ShowLook(
        look: (hover: false, focus: false, pressed: false),
        busy: busy,
        child: control(),
      ),
    ),
  );
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        SizedBox(width: 170, child: _Name(label)),
        at(busy: false),
        at(busy: true),
      ],
    ),
  );
}

class _Name extends StatelessWidget {
  const new(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return Text(
      text,
      style: theme.ui(
        strong ? t.text : t.textMuted,
        size: 12,
        weight: strong ? FontWeight.w600 : null,
      ),
    );
  }
}

/// A group's heading, with the two columns' names.
Widget _heading(String text, double cell) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 4),
  child: Row(
    children: [
      SizedBox(width: 170, child: _Name(text, strong: true)),
      SizedBox(width: cell, child: const _Name('rest')),
      SizedBox(width: cell, child: const _Name('busy')),
    ],
  ),
);

/// The rows of the sheet, in [cell] wide columns: buttons first, then
/// the pills and round buttons, links, icon buttons, rows and the
/// phone's.
List<Widget> busyRows({double cell = 220}) {
  Widget row(String label, Widget Function() control) =>
      busyRow(label, control, cell: cell);
  return [
    _heading('Button', cell),
    for (final kind in ButtonKind.values)
      row(
        kind.name,
        () => Button(
          label: kind == ButtonKind.primary ? 'Done' : 'Show logs',
          kind: kind,
          onPressed: _tap,
        ),
      ),
    for (final size in [ControlSize.compact, ControlSize.large])
      row(
        'primary, ${size.name}',
        () => ControlScale(
          size: size,
          child: const Button(
            label: 'Clean up',
            kind: ButtonKind.primary,
            onPressed: _tap,
          ),
        ),
      ),
    row(
      'icon',
      () =>
          const Button(label: 'Open', icon: Icons.open_in_new, onPressed: _tap),
    ),
    row(
      'hint',
      () => const Button(
        label: 'Send',
        kind: ButtonKind.primary,
        hint: '⌘N',
        onPressed: _tap,
      ),
    ),
    row(
      'menu',
      () => const Button(label: 'Start work', menu: true, onPressed: _tap),
    ),
    row(
      'SplitButton',
      () => const SplitButton(
        label: 'Squash and merge',
        entries: [MenuEntry('Rebase and merge', onPick: _tap)],
        onPressed: _tap,
      ),
    ),
    _heading('Pills and round buttons', cell),
    row('PillButton', () => const PillButton(label: 'Queue', onPressed: _tap)),
    row(
      'PillButton, icon',
      () => const PillButton(label: 'Stop', icon: Icons.stop, onPressed: _tap),
    ),
    row(
      'PillButton, small',
      () => const PillButton(label: 'Clean up…', small: true, onPressed: _tap),
    ),
    row(
      'PillButton, small, on',
      () => const PillButton(
        label: 'Preview',
        small: true,
        on: true,
        onPressed: _tap,
      ),
    ),
    for (final kind in RoundKind.values)
      row(
        'RoundButton, ${kind.name}',
        () => RoundButton(
          glyph: (color) => Icon(Icons.arrow_upward, size: 16, color: color),
          tooltip: 'Send',
          kind: kind,
          onPressed: _tap,
        ),
      ),
    _heading('Links', cell),
    row('LinkText', () => const LinkText('Settings › Agents', onTap: _tap)),
    row(
      'LinkText, in a line',
      () => Builder(
        builder: (context) {
          final theme = NushiTheme.of(context);
          return Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              Text(
                '#537 merged,',
                style: theme.ui(theme.t.textMuted, size: 12),
              ),
              const LinkText('Clean up…', size: 12, onTap: _tap),
            ],
          );
        },
      ),
    ),
    _heading('IconTap', cell),
    row(
      'plain',
      () => const IconTap(Icons.refresh, tooltip: 'Reload', onTap: _tap),
    ),
    row(
      'line, header',
      () => const IconTap.line(
        LineIcon.terminal,
        tooltip: 'Terminal',
        padding: IconTap.header,
        onTap: _tap,
      ),
    ),
    row(
      'held',
      () => const IconTap(
        Icons.push_pin_outlined,
        tooltip: 'Unpin',
        held: true,
        onTap: _tap,
      ),
    ),
    row(
      'lit',
      () => const IconTap.line(
        LineIcon.details,
        tooltip: 'Details',
        lit: true,
        onTap: _tap,
      ),
    ),
    row(
      'danger',
      () =>
          const IconTap(Icons.stop, tooltip: 'Stop', danger: true, onTap: _tap),
    ),
    _heading('Rows and the phone', cell),
    row(
      'Tap (no spinner)',
      () => const Tap(
        onTap: _tap,
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text('Water the ferns'),
      ),
    ),
    row(
      'PhoneButton',
      () => const SizedBox(
        width: 200,
        child: PhoneButton('Pair', primary: true, onTap: _tap),
      ),
    ),
    row(
      'PhoneButton, red',
      () => const SizedBox(
        width: 200,
        child: PhoneButton('Forget', destructive: true, onTap: _tap),
      ),
    ),
    row(
      'PhoneIcon',
      () => const PhoneIcon(Icons.refresh, label: 'Reload', onTap: _tap),
    ),
    row('PhoneLink', () => const PhoneLink('Try again', onTap: _tap)),
  ];
}
