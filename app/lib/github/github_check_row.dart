import 'dart:async';

import 'package:nushi/chats/status.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_parts.dart';
import 'package:nushi/github/pulls/pull_check_lines.dart';
import 'package:nushi/github/pulls/pull_lights.dart';
import 'package:nushi/github/send_to_agent.dart';
import 'package:nushi/theme/theme.dart';

/// A check's state as an icon and its color, by its kind ([checkKind]):
/// a neutral one, though it counts as passed, muted as GitHub draws it; a
/// cancelled one a stop sign ([cancelledIcon]) in the secondary ink.
(IconData, Color) checkIcon(Tokens t, GitHubCheck c) =>
    switch (checkKind(c.state)) {
      _ when c.state == 'neutral' => (Icons.remove_circle_outline, t.textMuted),
      CheckKind.passed => (Icons.check_circle_outline, t.done),
      CheckKind.failed => (Icons.cancel_outlined, t.crashed),
      CheckKind.cancelled => (cancelledIcon, t.textSecondary),
      CheckKind.running => (Icons.schedule, t.needs),
      CheckKind.skipped => (Icons.remove_circle_outline, t.textMuted),
    };

/// How long a check took ("4m 12s"), or '' when it hasn't ended.
String checkTook(GitHubCheck c) {
  final from = c.startedMs.toInt();
  final to = c.completedMs.toInt();
  if (from <= 0 || to < from) return '';
  return elapsed(Duration(seconds: (to - from) ~/ 1000));
}

/// A failed, cancelled or running check: its state, workflow and name,
/// whether it's required, how long it took, a failed one's Send to agent
/// and its link; a failed or cancelled one open, its annotations and its
/// log's end (an Actions job's, asked of GitHub).
class CheckRow extends StatefulWidget {
  const new({
    required this.daemon,
    required this.ref,
    required this.check,
    super.key,
  });

  final Daemon daemon;
  final GitHubRef ref;
  final GitHubCheck check;

  @override
  State<CheckRow> createState() => _CheckRowState();
}

class _CheckRowState extends State<CheckRow> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final c = widget.check;
    final (icon, color) = checkIcon(t, c);
    final failed = c.kind == CheckKind.failed;
    final more =
        (failed || c.kind == CheckKind.cancelled) &&
        (c.id != 0 || c.annotations.isNotEmpty || c.summary.isNotEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tap(
          onTap: more ? _toggle : null,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            children: [
              if (more)
                Icon(
                  _open ? Icons.expand_more : Icons.chevron_right,
                  size: 14,
                  color: t.textMuted,
                )
              else
                const SizedBox(width: 14),
              const SizedBox(width: 4),
              CheckMark(icon, size: 15, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (c.workflow.isNotEmpty)
                        TextSpan(
                          text: '${c.workflow} / ',
                          style: theme.ui(t.textMuted, size: 12),
                        ),
                      TextSpan(text: c.name),
                      if (c.title.isNotEmpty)
                        TextSpan(
                          text: '  ${c.title}',
                          style: theme.ui(t.textMuted, size: 12),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.ui(t.text, size: 12),
                ),
              ),
              if (c.required)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    'Required',
                    style: theme.ui(t.textMuted, size: 11.5),
                  ),
                ),
              // A cancelled one in GitHub's words, "Cancelled after 30m",
              // as its line in the merge card has it.
              if (c.kind == CheckKind.cancelled)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    checkWords(c),
                    style: theme.ui(color, size: 11.5),
                  ),
                )
              else ...[
                if (checkTook(c) case final took when took.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(took, style: theme.ui(t.textMuted, size: 11.5)),
                  ),
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(c.state, style: theme.ui(color, size: 11.5)),
                ),
              ],
              if (failed)
                SendIcon(
                  () => checkReply(widget.daemon, widget.ref, c),
                  what: c.workflow.isEmpty
                      ? c.name
                      : '${c.workflow} / ${c.name}',
                ),
              IconTap(
                Icons.open_in_new,
                size: 13,
                tooltip: 'Open on GitHub',
                onTap: c.url.isEmpty ? null : () => openWeb(context, c.url),
              ),
            ],
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.fromLTRB(34, 2, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final a in c.annotations)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${a.path}:${a.line}  ${a.message}',
                      style: theme.code(
                        a.level == 'failure' ? t.crashed : t.needs,
                        size: 11.5,
                      ),
                    ),
                  ),
                if (c.id != 0)
                  JobLog(
                    daemon: widget.daemon,
                    ref: widget.ref,
                    check: c,
                    maxHeight: 320,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The end of [check]'s log (an Actions job's: its id isn't 0), or with
/// [failing] its failing part ([failingPart]), asked of GitHub when it
/// first shows (each time it opens: the daemon keeps the tail), in a box
/// of [maxHeight] at most that shows the end.
class JobLog extends StatefulWidget {
  const new({
    required this.daemon,
    required this.ref,
    required this.check,
    required this.maxHeight,
    super.key,
    this.failing = false,
  });

  final Daemon daemon;
  final GitHubRef ref;
  final GitHubCheck check;
  final double maxHeight;
  final bool failing;

  @override
  State<JobLog> createState() => _JobLogState();
}

class _JobLogState extends State<JobLog> {
  String? _log;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    try {
      final r = await widget.daemon.client.getGitHubJobLog(
        GetGitHubJobLogRequest(ref: widget.ref, job: widget.check.id),
      );
      final log = widget.failing ? failingPart(r.tail) : r.tail;
      if (mounted) setState(() => _log = log);
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return switch ((_log, _error)) {
      (_, final e?) => Text(e, style: theme.ui(t.crashed, size: 12)),
      (null, _) => Text(
        'Loading the log…',
        style: theme.ui(t.textMuted, size: 12),
      ),
      (final log?, _) => Container(
        constraints: BoxConstraints(maxHeight: widget.maxHeight),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: t.codeBlock,
          borderRadius: BorderRadius.circular(NushiTheme.control),
        ),
        child: SingleChildScrollView(
          reverse: true, // the end is what matters
          child: SelectableText(
            log.isEmpty ? '(an empty log)' : log,
            style: theme.code(t.text, size: 11.5),
          ),
        ),
      ),
    };
  }
}
