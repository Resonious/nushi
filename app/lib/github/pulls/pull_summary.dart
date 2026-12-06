import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_card.dart';
import 'package:nushi/github/pulls/pull_lights.dart';
import 'package:nushi/github/pulls/pull_rows.dart' show itemReady;
import 'package:nushi/text/plain_text.dart';
import 'package:nushi/theme/theme.dart';

/// A pull request on one line, as the collapsed PR widget shows it: its
/// number in its state's color, then for an open one what's going on
/// (failing, cancelled or running checks, the cancelled in the secondary
/// ink as they hold it back without failing; changes requested or a
/// reviewer waiting, threads not resolved, new comments), or "Ready" once
/// it can merge; "Draft", "Merged", "Closed" else. From the pull request
/// whole, else from its row's [item] (ADR 0140: the widget doesn't read it
/// whole), where a reviewer waited on is a review still required, and
/// checks with no counts (a host that refuses them) show without a number.
Widget pullSummary(
  BuildContext context,
  NushiTheme theme, {
  required int number,
  required GitHubPull? pull,
  GitHubItem? item,
  int unread = 0,
  VoidCallback? onCleanUp,
}) {
  final t = theme.t;
  const size = 12.0;
  final p = pull;
  Widget count(IconData icon, Color color, String words, String tip) => tooltip(
    context,
    tip,
    Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        CheckMark(icon, size: size + 1, color: color),
        if (words.isNotEmpty) Text(words, style: theme.ui(color, size: size)),
      ],
    ),
  );
  final it = p?.item ?? item;
  final parts = <Widget>[];
  if (it != null) {
    final tally = p == null ? null : countChecks(p);
    final failing = tally?.failing ?? it.checkCounts.failing;
    final cancelled = tally?.cancelled ?? it.checkCounts.cancelled;
    final running = tally?.running ?? it.checkCounts.running;
    // A host that refuses checks' counts (an older Enterprise server:
    // githubapi's noCounts) sends checks without counts: their state
    // alone, with no number.
    final uncounted = tally == null && !it.hasCheckCounts();
    final open = p == null
        ? it.unresolved
        : p.threads.where((x) => !x.resolved).length;
    final waiting = p == null
        ? it.review == 'review_required'
        : p.reviewers.any((r) => r.state == 'requested');
    // As the Merge control says it.
    final ready = p == null
        ? itemReady(it)
        : p.merge.blocks.isEmpty && !it.draft;
    switch (it.state) {
      case 'merged' || 'closed':
        parts.add(
          Text(
            stateWord(it),
            style: theme.ui(itemLook(t, it, pull: it.pull).$2, size: size),
          ),
        );
      case _ when it.draft:
        parts.add(Text('Draft', style: theme.ui(t.textMuted, size: size)));
      case _ when ready:
        parts.add(count(Icons.merge_type, t.done, 'Ready', 'Ready to merge'));
      default:
        if (uncounted && (it.checks == 'failure' || it.checks == 'error')) {
          parts.add(
            count(Icons.cancel_outlined, t.crashed, '', 'Checks failing'),
          );
        } else if (uncounted && it.checks == 'pending') {
          parts.add(count(Icons.schedule, t.needs, '', 'Checks running'));
        } else if (failing > 0) {
          parts.add(
            count(
              Icons.cancel_outlined,
              t.crashed,
              '$failing',
              'Checks: ${failingWords(failing: failing, cancelled: cancelled)}',
            ),
          );
        } else if (cancelled > 0) {
          parts.add(
            count(
              cancelledIcon,
              t.textSecondary,
              '$cancelled',
              'Checks: $cancelled cancelled',
            ),
          );
        } else if (running > 0) {
          parts.add(
            count(
              Icons.schedule,
              t.needs,
              '$running',
              'Checks: $running running',
            ),
          );
        }
        if (it.review == 'changes_requested') {
          parts.add(
            count(
              Icons.rate_review_outlined,
              t.crashed,
              '',
              'Changes requested',
            ),
          );
        } else if (waiting) {
          parts.add(
            tooltip(
              context,
              'A reviewer is waited on',
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.textMuted, width: 1.2),
                ),
              ),
            ),
          );
        }
        if (open > 0) {
          parts.add(
            count(
              Icons.forum_outlined,
              t.needs,
              '$open',
              counted(open, 'unresolved thread'),
            ),
          );
        }
    }
    if (unread > 0 && it.state == 'open') {
      parts.add(
        count(
          Icons.chat_bubble_outline,
          t.link,
          '$unread',
          counted(unread, 'new comment'),
        ),
      );
    }
  }
  return Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 7,
    children: [
      Text(
        '#$number',
        style: theme.code(
          it == null
              ? t.link
              : it.draft && it.state == 'open'
              ? t.textMuted
              : itemLook(t, it, pull: it.pull).$2,
          size: size,
        ),
      ),
      ...parts,
      if (onCleanUp != null)
        LinkText('Clean up…', size: size, onTap: onCleanUp),
    ],
  );
}
