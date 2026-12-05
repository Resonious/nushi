import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/vim_key_names.dart';
import 'package:nushi/keys/vim_key_rules.dart' show vimWorkingKeys;
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/jump_chip.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';

/// Below this width the transcript shows the mode's pill without Visual's
/// Reply and Side chat hints (a side chat's pane).
const vimHintsFrom = 400.0;

/// What the pill leaves clear left of the transcript's middle, where the
/// Jump chip is: half its look and a gap. Its round face mostly; its
/// widest look ("Needs you ↓") while a prompt waits.
double _chipRoom({required bool needs}) =>
    needs ? 64.0 : JumpChip.face / 2 + _chipGap;

/// Between the pill and the Jump chip.
const _chipGap = 6.0;

/// The pill's distance from the transcript's left and bottom edges.
const _inset = 12.0;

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
/// left a pill naming the mode, then what is pending (a count, a first
/// key, `f` waiting for its character). Vim's own keys go unsaid, since
/// people who turn the setting on know them; in Visual the two that are
/// Nushi's, Reply and Side chat, show beside the name with their keys.
/// They are labels, not buttons (a press would take the focus and the
/// selection); in a pane narrower than [vimHintsFrom] the pill shows
/// alone, and in a wider one it keeps left of the Jump chip, in the
/// middle, as wide as the chip is drawn ([needs]), showing the hints that
/// fit there. A hint flashing turns the pill amber, with its words, if
/// any. Lying over the pane, neither moves anything.
class VimCue extends StatelessWidget {
  const new(this.vim, {required this.width, required this.needs, super.key});

  final TranscriptVim vim;

  /// The transcript pane's width.
  final double width;

  /// Whether the Jump chip says a prompt waits, its widest look.
  final bool needs;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vim,
    builder: (context, _) {
      final mode = vim.mode;
      if (mode == VimMode.off) return const SizedBox.shrink();
      final t = NushiTheme.of(context).t;
      final narrow = width < vimHintsFrom;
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
              left: _inset,
              bottom: _inset,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: narrow
                      ? width - 2 * _inset
                      : width / 2 - _chipRoom(needs: needs) - _inset,
                ),
                child: _Pill(
                  mode,
                  hint: vim.hint,
                  pending: vim.pending,
                  hints: narrow ? const [] : _hints(mode),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// Visual's keys that are Nushi's and not Vim's, as bound now and
  /// written as people read them (⌃R), with their words, the one a narrow
  /// pane drops last first; none in Normal, and none for one without a
  /// key.
  List<(String, String)> _hints(VimMode mode) {
    if (mode == VimMode.normal) return const [];
    return [
      if (vimWorkingKeys(VimAction.reply.name) case final k
          when k.isNotEmpty && vim.canReply)
        (vimKeysText(k), 'Reply'),
      if (vimWorkingKeys(VimAction.side.name) case final k
          when k.isNotEmpty && vim.canSide)
        (vimKeysText(k), 'Side chat'),
    ];
  }
}

/// The mode's name in a pill as wide as the widest name, then the keys
/// [pending] as typed, then a flashing [hint]'s words, or else those of
/// [hints] (a key and its words each) that fit in the width it is given,
/// whole and in order, on a chip lifted off the text as the Jump chip
/// is: its fill and a soft shadow, no outline (ADR 0111). Pending keys
/// take the hints' place, so nothing slides along as they come and go;
/// words too long for the width wrap, the pill growing upwards.
class _Pill extends StatelessWidget {
  const new(
    this.mode, {
    required this.hint,
    required this.pending,
    required this.hints,
  });

  final VimMode mode;
  final VimHint? hint;
  final String pending;
  final List<(String, String)> hints;

  static const _widest = 'Visual line';

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final tone = hint == null ? NoteTone.accent : NoteTone.needs;
    final said = hint?.text;
    final ends = said != null || pending.isNotEmpty;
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
        padding: EdgeInsets.fromLTRB(3, 3, ends ? _end : 3, 3),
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
            if (pending.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: _gap),
                child: Text(
                  pending,
                  key: const ValueKey('vim pending'),
                  style: theme.code(t.text, size: 12),
                ),
              ),
            if (said != null)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    said,
                    style: theme.ui(t.needs, size: 12, weight: FontWeight.w600),
                  ),
                ),
              )
            else if (hints.isNotEmpty && pending.isEmpty)
              Flexible(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final fit = _fitting(context, box.maxWidth - _end);
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (key, words) in fit)
                          Padding(
                            padding: const EdgeInsets.only(left: _gap),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: _keyGap,
                              children: [
                                keyHint(context, key),
                                Text(words, style: _words(theme)),
                              ],
                            ),
                          ),
                        // The pill's own end, after the last hint shown.
                        if (fit.isNotEmpty) const SizedBox(width: _end - 3),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  static const _gap = 10.0; // before each hint
  static const _end = 10.0; // after the words or hints
  static const _keyGap = 4.0; // between a hint's key and its words

  static TextStyle _words(NushiTheme theme) =>
      theme.ui(theme.t.textSecondary, size: 12);

  /// The first of [hints] that fit in [room] together, measured as they
  /// are drawn, at the text's scale.
  List<(String, String)> _fitting(BuildContext context, double room) {
    final theme = NushiTheme.of(context);
    final keys = theme.code(theme.t.textMuted, size: 11);
    final style = DefaultTextStyle.of(context).style.merge(_words(theme));
    var left = room;
    final fit = <(String, String)>[];
    for (final (key, words) in hints) {
      final p = TextPainter(
        text: TextSpan(text: words, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final w = _gap + keyTextWidth(context, key, keys) + _keyGap + p.width;
      p.dispose();
      if (w.ceilToDouble() > left) break;
      left -= w.ceilToDouble();
      fit.add((key, words));
    }
    return fit;
  }

  static String _name(VimMode mode) => switch (mode) {
    VimMode.visual => 'Visual',
    VimMode.visualLine => _widest,
    VimMode.normal || VimMode.off => 'Normal',
  };
}
