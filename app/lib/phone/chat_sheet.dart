import 'dart:async';

import 'package:nushi/actions/run_action.dart' show PressPlace;
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_menu.dart';
import 'package:nushi/chats/fork_chat.dart';
import 'package:nushi/composer/pickers.dart' show ConfigNames;
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/phone/files_screen.dart';
import 'package:nushi/phone/ui.dart';
import 'package:nushi/sidebar/chat_pins.dart';
import 'package:nushi/tasks/background_commands.dart';
import 'package:nushi/tasks/subagents.dart';
import 'package:nushi/tasks/workflows.dart';
import 'package:nushi/theme/theme.dart';

/// The phone's chat ⋯: what the chat runs in (its folder, branch and
/// model) and what can be done to it from a phone: Rename, Fork ([onFork],
/// which shows the fork), Pin or Unpin, Sleep or Wake (in one place, as
/// the Mac's chat menu has them), Archive or Unarchive, and
/// Stop every subagent and background command that runs. Everything else
/// stays the Mac's. Each press shows something at once (ADR 0153): Pin,
/// Sleep and Archive close the sheet first, the chat's screen asking
/// their questions and showing their errors; Wake and Stop are busy until
/// done, then close it.
Future<void> showChatSheet(
  BuildContext context,
  Daemon daemon,
  ChatState chat, {
  VoidCallback? onFork,
}) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: NushiTheme.of(context).t.raised,
  showDragHandle: true,
  builder: (_) => ChatSheet(daemon, chat, screen: context, onFork: onFork),
);

class ChatSheet extends StatefulWidget {
  const new(
    this.daemon,
    this.chat, {
    required this.screen,
    super.key,
    this.onFork,
  });

  final Daemon daemon;
  final ChatState chat;

  /// The chat's screen, under the sheet: where what goes on once the
  /// sheet has closed asks and says.
  final BuildContext screen;

  /// Forks the chat (the sheet closes first).
  final VoidCallback? onFork;

  @override
  State<ChatSheet> createState() => _ChatSheetState();
}

class _ChatSheetState extends State<ChatSheet> {
  String? _branch; // asked of the daemon; '' when not a repository

  @override
  void initState() {
    super.initState();
    final chat = widget.chat;
    if (chat.worktree case final wt?) {
      _branch = wt.branch;
    } else if (!chat.scratch) {
      widget.daemon.client
          .getFolderStatus(GetFolderStatusRequest(folder: chat.folder))
          .then(
            (s) => mounted ? setState(() => _branch = s.branch) : null,
            onError: (_) => mounted ? setState(() => _branch = '') : null,
          )
          .ignore();
    }
  }

  /// The running subagents, background commands and workflows it can
  /// stop.
  List<String> get _running => [
    for (final s in subagentsOf(widget.chat.withRunning))
      if (subagentStoppable(s)) s.call.id,
    for (final it in backgroundCommandsOf(widget.chat.withRunning))
      if (commandRunning(it)) it.id,
    for (final it in workflowsOf(widget.chat.withRunning))
      if (workflowLive(it.workflow)) it.id,
  ];

  /// What Stop names when one task runs: a workflow by its name.
  String _stopOne(String id) {
    final wf = workflowsOf(widget.chat.withRunning)
        .where((it) => it.id == id)
        .firstOrNull;
    return wf == null
        ? 'Stop the background task'
        : 'Stop Workflow: ${wf.workflow.name}';
  }

  Future<void> _rename() async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(widget.chat.title),
    );
    if (title == null || title.trim().isEmpty || !mounted) return;
    await tryOrShow(
      context,
      () => widget.daemon.client.renameChat(
        RenameChatRequest(chatId: widget.chat.id, title: title.trim()),
      ),
    );
  }

  /// Runs [action], then closes the sheet: its button is busy meanwhile.
  Future<void> _then(Future<void> Function() action) async {
    await action();
    if (mounted) Navigator.pop(context);
  }

  /// Closes the sheet, then runs [action] from the chat's screen (its
  /// questions asked there, its error shown there): what it does shows at
  /// once, the sheet gone.
  void _after(Future<void> Function(BuildContext screen) action) {
    final screen = widget.screen;
    Navigator.pop(context);
    if (screen.mounted) PressPlace.of(screen).run(() => action(screen));
  }

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    final chat = widget.chat;
    final d = widget.daemon;
    final model = chat.option('model');
    final modelName = model == null || model.current.isEmpty
        ? null
        : model.currentName;
    final (name, parent) = folderParts(chat.folder, scratch: chat.scratch);
    final running = _running;
    Widget info(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(label, style: phoneText(context, color: t.textMuted)),
          ),
          Expanded(child: Text(value, style: phoneText(context))),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            info('Folder', parent.isEmpty ? name : '$name  $parent'),
            if (_branch case final b? when b.isNotEmpty) info('Branch', b),
            if (modelName != null) info('Model', modelName),
            info('Agent', chat.agentName),
            const SizedBox(height: 12),
            for (final (label, run, destructive) in [
              ('Rename…', _rename, false),
              (
                'Files',
                // Closed first: the files' screen goes over the chat's.
                () {
                  Navigator.of(context)
                    ..pop()
                    ..push(
                      MaterialPageRoute<void>(
                        builder: (_) => FilesScreen(d, chat),
                      ),
                    );
                },
                false,
              ),
              if (widget.onFork case final fork? when canForkChat(d, chat))
                (
                  'Fork',
                  // Closed first: the fork's screen goes over the chat's.
                  () {
                    Navigator.pop(context);
                    fork();
                  },
                  false,
                ),
              if (canPinChat(d, chat))
                (
                  chat.pin > 0 ? 'Unpin' : 'Pin',
                  () => _after((_) => toggleChatPin(d, chat)),
                  false,
                ),
              if (chat.canSleep && !chat.archived)
                (
                  'Sleep',
                  () => _after((screen) => sleepChat(screen, chat, d)),
                  false,
                )
              else if (canWakeChat(d, chat))
                ('Wake', () => _then(() => wakeChat(context, chat, d)), false),
              if (running.isNotEmpty)
                (
                  running.length == 1
                      ? _stopOne(running.single)
                      : 'Stop ${running.length} background tasks',
                  () => _then(
                    () => Future.wait([
                      for (final id in running) stopTask(d, chat, id),
                    ]),
                  ),
                  true,
                ),
              (
                chat.archived ? 'Unarchive' : 'Archive',
                () => _after((screen) => archiveChat(screen, chat, d)),
                false,
              ),
            ])
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: PhoneButton(label, destructive: destructive, onTap: run),
              ),
          ],
        ),
      ),
    );
  }
}

/// Rename's box, which owns its text (the dialog outlives the pick while
/// it animates away).
class _RenameDialog extends StatefulWidget {
  const new(this.title);

  final String title;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _text = TextEditingController(text: widget.title);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => nushiDialog(
    'Rename',
    TextField(
      controller: _text,
      autofocus: true,
      style: phoneText(context),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    [
      Button(label: 'Cancel', onPressed: () => Navigator.pop(context)),
      Button(
        label: 'Rename',
        kind: ButtonKind.primary,
        onPressed: () => Navigator.pop(context, _text.text),
      ),
    ],
  );
}
