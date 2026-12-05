import 'dart:async';

import 'package:nushi/controls/inline_edit.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' as pb;
import 'package:nushi/keys/keys.dart';
import 'package:nushi/terminals/terminal_panel.dart';
import 'package:nushi/terminals/terminals.dart';
import 'package:nushi/theme/theme.dart';

/// Closes a terminal, asking first when a program other than the shell
/// runs in it, as the daemon says when asked now ([Terminals.refresh]), or
/// as the app knew it when it can't be asked.
Future<void> closeTerminal(
  BuildContext context,
  Terminals terms,
  pb.Terminal known,
) async {
  await terms.refresh(known.chatId);
  if (!context.mounted) return;
  final t =
      terms.of(known.chatId)?.where((x) => x.id == known.id).firstOrNull ??
      known;
  if (t.program.isNotEmpty &&
      !t.exited &&
      !await confirm(
        context,
        'Close this terminal?',
        '“${t.program}” is still running in it. Closing the terminal ends it.',
        'Close',
        destructive: true,
      )) {
    return;
  }
  if (context.mounted) await tryOrShow(context, () => terms.close(t.id));
}

/// The panel's tab bar: a tab per terminal (drag to reorder, double-click
/// to rename), "+" for a new one, and a button that hides the panel.
class TerminalTabs extends StatelessWidget {
  const new({
    required this.chatId,
    required this.terms,
    required this.list,
    required this.onHide,
    super.key,
  });

  final String chatId;
  final Terminals terms;
  final List<pb.Terminal> list;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return Container(
      height: 32,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              buildDefaultDragHandles: false,
              proxyDecorator: (child, _, _) => child,
              itemCount: list.length,
              onReorderItem: (from, to) => terms.move(chatId, from, to),
              footer: IconTap(
                Icons.add,
                tooltip: withKey('New terminal', keyLabel(newTerminalKey)),
                onTap: () => tryOrShow(context, () => terms.open(chatId)),
              ),
              itemBuilder: (context, i) => ReorderableDragStartListener(
                key: ValueKey(list[i].id),
                index: i,
                child: _Tab(
                  info: list[i],
                  terms: terms,
                  active: list[i].id == terms.active[chatId],
                ),
              ),
            ),
          ),
          IconTap(
            Icons.keyboard_arrow_down,
            tooltip: withKey('Hide terminal', keyLabel(toggleTerminalKey)),
            onTap: onHide,
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatefulWidget {
  const new({required this.info, required this.terms, required this.active});

  final pb.Terminal info;
  final Terminals terms;
  final bool active;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  bool _renaming = false;
  final _double = DoubleClick();

  // The first click shows the tab at once; a second renames (without
  // showing it again, which would hand the keyboard to the shell).
  void _tap() {
    if (_double()) return setState(() => _renaming = true);
    widget.terms.show(widget.info.chatId, widget.info.id);
  }

  void _done(String? name) {
    setState(() => _renaming = false);
    widget.terms.session(widget.info).focus.requestFocus();
    if (name != null && name != terminalName(widget.info)) {
      unawaited(
        tryOrShow(context, () => widget.terms.rename(widget.info.id, name)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final info = widget.info;
    final color = info.exited
        ? t.textMuted
        : widget.active
        ? t.text
        : t.textSecondary;
    final label = _renaming
        ? SizedBox(
            width: 160,
            child: InlineEdit(
              text: terminalName(info),
              style: theme.ui(t.text, size: 12),
              hint: 'Name',
              onDone: _done,
            ),
          )
        : ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              terminalName(info),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.ui(color, size: 12),
            ),
          );
    return Hover(
      builder: (context, {required hover}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 1),
        child: Tap(
          selected: widget.active,
          onTap: _tap,
          padding: const EdgeInsets.only(left: 9, right: 2),
          child: Row(
            children: [
              if (info.program.isNotEmpty && !info.exited) ...[
                // A command runs: not the agent, so only here.
                tooltip(
                  context,
                  'A command is running',
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: t.running,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              label,
              if (info.exited) ...[
                const SizedBox(width: 6),
                Text(
                  info.exitCode < 0 ? 'killed' : 'exit ${info.exitCode}',
                  style: theme.code(t.textMuted, size: 11),
                ),
              ],
              Opacity(
                opacity: hover || widget.active ? 1 : 0,
                child: IconTap(
                  Icons.close,
                  size: 12,
                  tooltip: withKey('Close', keyLabel(closeTerminalKey)),
                  onTap: () => closeTerminal(context, widget.terms, info),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
