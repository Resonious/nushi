import 'package:nushi/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript_vim.dart';

/// Below this width the transcript shows the mode's pill alone, without
/// its key hints (a side chat's pane).
const vimHintsFrom = 400.0;

/// The transcript's Vim keys' cursor, painted over the transcript's
/// column inside its scroll view, so it scrolls with the text and what
/// floats over the transcript stays on top: a block over the character
/// in [block], or a 2-point ring in [ring] round a chip. Cut off by the
/// scroll view nearest the character (a code block's own). It paints
/// again only as [vim] says ([TranscriptVim.paints]); off, it does
/// nothing.
class VimCursorPainter extends CustomPainter {
  new(this.vim, {required this.block, required this.ring})
    : super(repaint: vim.paints);

  final TranscriptVim vim;
  final Color block;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final at = vim.cursorAt();
    if (at == null) return;
    canvas.save();
    if (at.clip case final clip?) canvas.clipRect(clip);
    if (at.chip) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          at.rect.inflate(1),
          const Radius.circular(NushiTheme.control),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = ring,
      );
    } else {
      canvas.drawRect(at.rect, Paint()..color = block);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(VimCursorPainter old) =>
      old.vim != vim || old.block != block || old.ring != ring;
}

/// The transcript's Vim keys' mode as the transcript shows it, over its
/// pane: a 2-point focus ring inside the pane's edge, and at its bottom
/// left a pill naming the mode with the keys that matter in it. The
/// hints are labels, not buttons (a press would take the focus and the
/// selection); in a pane narrower than [vimHintsFrom] the pill shows
/// alone. A hint flashing turns the pill amber, with its words, if any,
/// in place of the key hints. Lying over the pane, neither moves
/// anything.
class VimCue extends StatelessWidget {
  const new(this.vim, {required this.width, super.key});

  final TranscriptVim vim;

  /// The transcript pane's width.
  final double width;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vim,
    builder: (context, _) {
      final mode = vim.mode;
      if (mode == VimMode.off) return const SizedBox.shrink();
      final t = NushiTheme.of(context).t;
      return IgnorePointer(
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: t.focus, width: 2),
                ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 12,
              child: _Pill(
                mode,
                hint: vim.hint,
                hints: width < vimHintsFrom ? const [] : _hints(mode),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// The keys that matter in [mode], with their words.
  List<(String, String)> _hints(VimMode mode) => mode == VimMode.normal
      ? const [('v', 'Select'), ('V', 'Lines'), ('i', 'Write')]
      : [
          ('y', 'Copy'),
          if (vim.canReply) ('r', 'Reply'),
          if (vim.canSide) ('s', 'Side chat'),
          ('Esc', 'Normal'),
        ];
}

/// The mode's name in a pill as wide as the widest name, then [hints]
/// (a key and its words each), or a flashing [hint]'s words, on a chip
/// lifted off the text as the Jump chip is: its fill and a soft shadow,
/// no outline (ADR 0111).
class _Pill extends StatelessWidget {
  const new(this.mode, {required this.hint, required this.hints});

  final VimMode mode;
  final VimHint? hint;
  final List<(String, String)> hints;

  static const _widest = 'Visual line';

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final tone = hint == null ? NoteTone.accent : NoteTone.needs;
    final said = hint?.text;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.lifted,
        borderRadius: BorderRadius.circular(NushiTheme.pill),
        boxShadow: [
          BoxShadow(
            color: t.shadow,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          3,
          3,
          said == null && hints.isEmpty ? 3 : 10,
          3,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // As wide in every mode, so the hints never move.
            Stack(
              children: [
                Visibility.maintain(
                  visible: false,
                  child: NotePill(_widest, tone: tone),
                ),
                Positioned.fill(
                  child: NotePill(
                    _name(mode),
                    key: const ValueKey('vim mode'),
                    tone: tone,
                  ),
                ),
              ],
            ),
            if (said != null)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Text(
                  said,
                  style: theme.ui(t.needs, size: 12, weight: FontWeight.w600),
                ),
              )
            else
              for (final (key, words) in hints)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      keyHint(context, key),
                      Text(words, style: theme.ui(t.textSecondary, size: 12)),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  static String _name(VimMode mode) => switch (mode) {
    VimMode.visual => 'Visual',
    VimMode.visualLine => _widest,
    VimMode.normal || VimMode.off => 'Normal',
  };
}
