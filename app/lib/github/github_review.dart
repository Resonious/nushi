import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/comment_box.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/spelling/spell_check.dart';
import 'package:nushi/spelling/spell_field.dart';
import 'package:nushi/text/plain_text.dart';
import 'package:nushi/theme/theme.dart';

/// My review's inline comments not sent yet, by pull request; on the Mac
/// they outlive a restart (ADR 0073). They go to GitHub with the review
/// (Review…), never before.
final Map<String, List<GitHubDraft>> _drafts = runMap();

/// Says the drafts changed, for the views that show them.
final ValueNotifier<int> draftsChanged = ValueNotifier(0);

String _key(GitHubRef r) => '${r.host} ${r.repo} ${r.number}';

/// The key of the box on [r] for [what] (`comment`, `review`,
/// `thread <id>`, `line <path>…`), whose text is kept until posted
/// ([CommentBox.draft]).
String githubDraft(GitHubRef r, String what) => 'github ${_key(r)} $what';

/// Every pull request's drafts, by key.
Map<String, List<GitHubDraft>> get keptReviewDrafts => _drafts;

/// Puts back the drafts read at start.
void restoreReviewDrafts(Map<String, List<GitHubDraft>> drafts) => _drafts
  ..clear()
  ..addAll(drafts);

/// A pull request's drafts.
List<GitHubDraft> reviewDrafts(GitHubRef r) => _drafts[_key(r)] ?? const [];

/// Keeps a pull request's drafts.
void setDrafts(GitHubRef r, List<GitHubDraft> drafts) {
  _drafts[_key(r)] = drafts;
  draftsChanged.value++;
}

/// No pull request's drafts (tests: each starts with none).
@visibleForTesting
void forgetReviewDrafts() {
  _drafts.clear();
  draftsChanged.value = 0;
}

/// Asks for the review (comment, approve, request changes, and what it
/// says) and submits it with the drafts, and with my review pending on
/// GitHub if there is one; then [onDone]. On [mine], my own pull request,
/// it only comments: GitHub refuses the rest.
Future<void> submitReview(
  BuildContext context,
  Daemon daemon,
  GitHubPull pull, {
  required Future<void> Function() onDone,
  bool mine = false,
}) async {
  final chat = SpellChat.of(context); // the dialog's route is outside it
  final sent = await showDialog<bool>(
    context: context,
    builder: (_) =>
        SpellChat(chat, child: _ReviewDialog(daemon, pull, mine: mine)),
  );
  if (sent ?? false) await onDone();
}

class _ReviewDialog extends StatefulWidget {
  const new(this.daemon, this.pull, {required this.mine});

  final Daemon daemon;
  final GitHubPull pull;
  final bool mine;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  var _event = 'comment';
  bool _busy = false;
  String? _error;

  /// What the review says, kept (Cancel too) until it's submitted; spell
  /// checked ([SpellField]).
  late final String _draft = githubDraft(widget.pull.item.ref, 'review');
  late final ComposerText _body = ComposerText()
    ..text = commentDraft(_draft)
    ..addListener(() => keepCommentDraft(_draft, _body.text));

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final p = widget.pull;
    setState(() {
      _busy = true;
      _error = null;
    });
    final drafts = reviewDrafts(p.item.ref);
    try {
      await widget.daemon.client.submitGitHubReview(
        SubmitGitHubReviewRequest(
          host: p.item.ref.host,
          pull: p.item.id,
          headOid: p.headOid,
          pendingReview: p.pendingReview,
          event: _event,
          body: _body.text.trim(),
          drafts: drafts,
        ),
      );
      // Cleared here, not from the dialog's result: once GitHub has them
      // they must never go with another review.
      setDrafts(p.item.ref, [
        for (final d in reviewDrafts(p.item.ref))
          if (!drafts.any((s) => identical(s, d))) d,
      ]);
      keepCommentDraft(_draft, '');
      if (mounted) Navigator.pop(context, true);
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final p = widget.pull;
    final n = reviewDrafts(p.item.ref).length;
    final inline = [
      if (n > 0) '${counted(n, 'inline comment')} from here',
      if (p.pendingComments > 0)
        '${p.pendingComments} in your review pending on GitHub',
    ];
    // Once it's sent it can't be called off (Esc, the barrier): it stays to
    // say how it went.
    final dialog = nushiDialog(
      'Review #${p.item.ref.number}',
      SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.mine) ...[
              Segmented(
                value: _event,
                onCard: true,
                segments: const [
                  ('comment', 'Comment'),
                  ('approve', 'Approve'),
                  ('request_changes', 'Request changes'),
                ],
                onChanged: (v) => setState(() => _event = v),
              ),
              const SizedBox(height: 10),
            ],
            SpellField(
              _body,
              builder: (context, focus, menu) => TextField(
                controller: _body,
                focusNode: focus,
                autofocus: true,
                minLines: 3,
                maxLines: 8,
                enabled: !_busy,
                onTap: menu.tapped,
                contextMenuBuilder: menu.toolbar,
                decoration: const InputDecoration(
                  hintText: 'What the review says (Markdown)',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              inline.isEmpty
                  ? 'No inline comments: select lines in Files to add some'
                  : 'With ${inline.join(' and ')}.',
              style: theme.ui(t.textMuted, size: 12),
            ),
            if (_error case final e?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(e, style: theme.ui(t.crashed, size: 12)),
              ),
          ],
        ),
      ),
      [
        Button(
          label: 'Cancel',
          onPressed: _busy ? null : () => Navigator.pop(context, false),
        ),
        Button(
          label: _busy ? 'Submitting…' : 'Submit review',
          roomFor: const ['Submitting…', 'Submit review'],
          kind: ButtonKind.primary,
          onPressed: _busy ? null : _submit,
        ),
      ],
    );
    return PopScope(canPop: !_busy, child: dialog);
  }
}
