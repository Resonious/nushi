import 'dart:math';

import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/controls/loading.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/transcript_entries.dart';

/// What a chat's transcript shows over its list while there is none to
/// see yet: its snapshot on its way, or the list filling in, unseen, up to
/// the place it was left at. A spinner and "Loading the chat…", with how
/// far the fill has come once that is known ([percent]); once a load
/// failed, why ([error]), in the failure's ink, as it tries again.
class TranscriptLoading extends StatelessWidget {
  const new({super.key, this.percent, this.error = ''});

  /// How much of the fill is built, 0 to 100; null while no total is known
  /// (the snapshot on its way, a page to the place being asked for).
  final int? percent;

  /// Why the last load failed; '' while none has.
  final String error;

  /// The words' size: a little over the transcript's own, as the one thing
  /// in the pane.
  static const _size = 14.0;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    if (error.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.all(NushiTheme.gutter),
        child: LoadingText(
          '',
          error: "Couldn't load the chat, trying again: $error",
          size: _size,
        ),
      );
    }
    final digits = theme
        .ui(t.textMuted, size: _size)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Semantics(
      container: true,
      label: percent == null
          ? 'Loading the chat'
          : 'Loading the chat, $percent%',
      excludeSemantics: true,
      // The number's room, "100%" wide, kept on both sides from the first
      // frame: the spinner and the words sit in the middle, and neither
      // moves as the number comes and grows. A narrow pane (a side
      // chat's) wraps the words, never cuts them.
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          _room(digits, null),
          SizedBox.square(
            dimension: 16,
            child: Spinner(strokeWidth: 2, color: t.textSecondary),
          ),
          const Flexible(child: LoadingText('Loading the chat…', size: _size)),
          _room(digits, percent),
        ],
      ),
    );
  }

  /// The number's room, as wide as "100%", with [percent] in it if known.
  static Widget _room(TextStyle digits, int? percent) => Stack(
    children: [
      Text('100%', style: digits.copyWith(color: Colors.transparent)),
      if (percent case final p?) Text('$p%', style: digits),
    ],
  );
}

/// Whether [chat]'s transcript is on its way: its snapshot, or the agent's
/// replay as a chat that slept reopens with no copy kept (its snapshot
/// came with nothing in it). Not a new chat's start, which has nothing to
/// show ([ChatState.slept]).
bool awaitsTranscript(ChatState chat) =>
    chat.items.isEmpty &&
    (chat.loading || chat.loaded && chat.slept && reopening(chat));

/// How much of the fill up to a kept place is built, 0 to 100, where a
/// true total is known, else null.
///
/// Up to an anchor's item ([anchorItem]): the entries from the one holding
/// it to the end against the last [built] of [entries]; null while that
/// item isn't loaded yet (its page is asked for). Up to a distance from the
/// bottom ([kept]): the list's scrollable height so far ([extent]) against
/// it.
int? fillPercent({
  required List<Object> entries,
  required int built,
  String? anchorItem,
  double? kept,
  double? extent,
}) {
  if (anchorItem != null) {
    final at = entries.indexWhere(
      (e) => entryItems(e).any((it) => it.id == anchorItem),
    );
    if (at < 0) return null;
    final need = entries.length - at;
    return (100 * min(built, need) / need).floor();
  }
  if (kept != null && extent != null && kept > 0) {
    return (100 * min(1, extent / kept)).floor();
  }
  return null;
}
