import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/text/plain_text.dart';

/// What Changes' Push says of a folder's [status] (ADR 0079's push
/// amendment), from git's refs as last fetched: the label and the words
/// under the pointer, and whether it would send anything. A push the
/// daemon won't make is off, with its reason under the pointer.
({String label, String tip, bool sends}) pushLook(
  GetFolderStatusResponse status,
) {
  final branch = status.branch;
  if (status.pushRefused.isNotEmpty) {
    return (
      label: 'Push',
      tip: "Can't push from here. ${capital(status.pushRefused)}.",
      sends: false,
    );
  }
  final asks = status.pushDefault
      ? " It's the remote's default branch: you'll be asked first."
      : '';
  if (status.unpublished) {
    return (
      label: 'Publish',
      tip:
          "$branch isn't on the remote yet: Publish pushes it and tracks "
          'it there.$asks',
      sends: true,
    );
  }
  final n = status.unpushed;
  if (n > 0) {
    return (
      label: 'Push ($n)',
      tip:
          'Push ${n == 1 ? 'the commit' : '$n commits'} the remote '
          "doesn't have to $branch, as your git push would.$asks",
      sends: true,
    );
  }
  return (label: 'Push', tip: 'Nothing to push from this branch', sends: false);
}

/// Changes' Push: off with nothing to push, Push (n) with commits the
/// remote lacks, Publish for a branch it doesn't have; its spinner while
/// git pushes; after a failure, Push failed in red with git's words under
/// the pointer (and in the failure toast) until it's pressed again or the
/// branch moves. [onPush] pushes, asking first for the remote's default
/// branch.
class PushButton extends StatefulWidget {
  const new({
    required this.status,
    required this.onPush,
    this.short = false,
    this.bare = false,
    super.key,
  });

  final GetFolderStatusResponse status;
  final Future<void> Function() onPush;

  /// In a short bar: no icon, and Failed for Push failed.
  final bool short;

  /// In a bar too short for its label: its icon alone, in red after a
  /// failure, one width in every state, its label and state under the
  /// pointer.
  final bool bare;

  @override
  State<PushButton> createState() => _PushButtonState();
}

class _PushButtonState extends State<PushButton> {
  /// What the last push's git said when it failed.
  String? _failed;

  /// The label at the last press: its room is kept, so a push that lands
  /// (Push (3) turning into Push) moves nothing either.
  String? _pressed;

  @override
  void didUpdateWidget(PushButton old) {
    super.didUpdateWidget(old);
    final (a, b) = (old.status, widget.status);
    if (a.branch != b.branch ||
        a.unpushed != b.unpushed ||
        a.unpublished != b.unpublished) {
      _failed = null; // the branch moved: what failed is past
    }
    if (a.branch != b.branch) _pressed = null;
  }

  Future<void> _push() async {
    setState(() {
      _pressed = _failed == null ? pushLook(widget.status).label : _pressed;
      _failed = null;
    });
    try {
      await widget.onPush();
    } on Object catch (e) {
      if (mounted) setState(() => _failed = errorText(e));
      rethrow; // the press's own failure toast says it too
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = pushLook(widget.status);
    final failed = _failed;
    final short = widget.short;
    final bare = widget.bare;
    final failedLabel = short ? 'Failed' : 'Push failed';
    final label = failed == null ? look.label : failedLabel;
    final tip = failed != null ? '$failed\n\nPress to try again.' : look.tip;
    return Button(
      key: const ValueKey('push'),
      label: bare ? '' : label,
      icon: short && !bare
          ? null
          : failed != null
          ? Icons.error_outline
          : Icons.arrow_upward,
      kind: failed != null ? ButtonKind.danger : ButtonKind.secondary,
      // Bare, what the label would say goes first.
      tooltip: bare
          ? '${failed == null ? look.label : 'Push failed'}\n\n$tip'
          : tip,
      // As wide as the label at the press and the failure's, so neither a
      // failure nor a push that lands moves anything beside it; bare, a
      // square in every state.
      roomFor: bare ? const [] : [look.label, failedLabel, ?_pressed],
      onPressed: look.sends || failed != null ? _push : null,
    );
  }
}

/// Whether a push was refused as one of the remote's default branch the
/// user hadn't confirmed (the daemon's reason `default_branch`).
bool defaultBranchRefused(Object e) =>
    e is ConnectException && refusedFor(e, 'default_branch');
