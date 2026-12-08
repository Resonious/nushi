import 'package:file_selector/file_selector.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/text/text_width.dart';
import 'package:nushi/theme/theme.dart';

/// [folder]'s folders from the root ("/Users/me/tally": Users, me,
/// tally); the root alone is "/", and a [scratch] folder "No folder".
List<String> pathSegments(String folder, {bool scratch = false}) {
  if (scratch) return const ['No folder'];
  final parts = folder.split('/').where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? const ['/'] : parts;
}

/// The segment that stands for folders left out.
const pathGap = '…';

/// Which of [segments] show in [room], each as wide as [width] says (the
/// last told apart) and [between] apart: all where all fit; else the
/// first, [pathGap] for the middle ones and as many of the last as fit,
/// the last always; short of room for the first, [pathGap] and the last;
/// short of that the last alone, which its text then cuts.
List<String> segmentsThatFit(
  List<String> segments,
  double Function(String segment, {required bool last}) width,
  double room, {
  required double between,
}) {
  double span(List<String> s) {
    var w = -between;
    for (final (i, part) in s.indexed) {
      w += width(part, last: i == s.length - 1) + between;
    }
    return w;
  }

  if (segments.length < 2 || span(segments) <= room) return segments;
  final n = segments.length;
  final last = segments.last;
  for (var k = n - 2; k >= 1; k--) {
    final shown = [segments.first, pathGap, ...segments.sublist(n - k)];
    if (span(shown) <= room) return shown;
  }
  if (span([pathGap, last]) <= room) return [pathGap, last];
  return [last];
}

/// A settings page's folder (MCP servers', Skills'): a filled field as
/// wide as its place, a folder icon, then the folder's path as segments
/// with a small chevron between them, the last (the folder's own name)
/// in the strong text at medium weight, and a ▾ at its right end; it
/// opens the recent folders and Choose folder…, each picked one [onShow]n.
/// Short of room the middle folders go into one "…", the last kept whole
/// while it fits. Space and Enter open it, as any [MenuField].
class PathBar extends StatelessWidget {
  const new(this.daemon, this.folder, {required this.onShow, super.key});

  final Daemon daemon;
  final String folder;
  final ValueChanged<String> onShow;

  static const _iconGap = 6.0;
  static const _chevron = 12.0;
  static const _chevronGap = 3.0;

  /// The room a chevron takes between two segments.
  static const double between = _chevron + 2 * _chevronGap;

  bool get _scratch =>
      daemon.chats.values.any((c) => c.scratch && c.folder == folder);

  Future<void> _choose() async {
    final f = await getDirectoryPath(confirmButtonText: 'Show');
    if (f != null) onShow(f);
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final size = ControlSize.of(context);
    final scratch = _scratch;
    final segments = pathSegments(folder, scratch: scratch);
    final strong = theme.ui(t.text, size: size.text, weight: FontWeight.w500);
    final plain = theme.ui(t.textSecondary, size: size.text);
    return MenuField(
      tooltip: scratch ? '' : tildePath(folder),
      entries: folderEntries(
        daemon,
        checked: folder,
        onPick: (f) => f == null ? _choose() : onShow(f),
      ),
      label: LayoutBuilder(
        builder: (context, box) {
          final room = box.maxWidth - size.icon - _iconGap;
          final shown = segmentsThatFit(
            segments,
            (s, {required last}) =>
                textWidth(context, s, last ? strong : plain),
            room,
            between: between,
          );
          final chevron = Padding(
            padding: const EdgeInsets.symmetric(horizontal: _chevronGap),
            child: Icon(
              Icons.chevron_right,
              size: _chevron,
              color: t.textMuted,
            ),
          );
          return SizedBox(
            width: box.maxWidth.isFinite ? box.maxWidth : null,
            child: Row(
              children: [
                Icon(
                  Icons.folder_outlined,
                  size: size.icon,
                  color: t.textSecondary,
                ),
                const SizedBox(width: _iconGap),
                for (final (i, s) in shown.indexed) ...[
                  if (i > 0) chevron,
                  if (i == shown.length - 1)
                    Flexible(
                      child: Text(
                        s,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: strong,
                      ),
                    )
                  else
                    Text(s, maxLines: 1, softWrap: false, style: plain),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
