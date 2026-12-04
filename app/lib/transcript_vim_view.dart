import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript_vim.dart';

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
