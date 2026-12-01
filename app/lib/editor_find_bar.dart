part of 'editor_find.dart';

/// The find bar, while it's open, for the editor's top right (where
/// Changes' sits), and what brings the current match into view, clear of
/// it. Laid over the editor, whose lines are [lines], its text area right
/// of [gutter], scrolled by [down].
class EditorFindBar extends StatefulWidget {
  const new({
    required this.find,
    required this.lines,
    required this.gutter,
    required this.down,
    super.key,
  });

  final EditorFind find;
  final EditorLines lines;
  final GlobalKey gutter;
  final ScrollController down;

  @override
  State<EditorFindBar> createState() => _EditorFindBarState();
}

class _EditorFindBarState extends State<EditorFindBar> {
  final GlobalKey _bar = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.find.onReveal = _reveal;
  }

  @override
  void didUpdateWidget(EditorFindBar old) {
    super.didUpdateWidget(old);
    if (old.find == widget.find) return;
    if (old.find.onReveal == _reveal) old.find.onReveal = null;
    widget.find.onReveal = _reveal;
  }

  @override
  void dispose() {
    if (widget.find.onReveal == _reveal) widget.find.onReveal = null;
    super.dispose();
  }

  /// Brings [hit] into view for the ask [asked], after the frame: once
  /// its line is laid out, onto it ([_onto]); until then, near where it
  /// should be by re_editor's own line height (what it counts the lines
  /// not laid out at: a wrapped line's height is known only once laid
  /// out), and again after the next frame, [tries] times at most. Dropped
  /// once a later ask has its own on the way, so steps quicker than
  /// frames end on the last one's.
  void _reveal(SegmentHit hit, int asked, [int tries = 30]) =>
      SchedulerBinding.instance.addPostFrameCallback((_) {
        final f = widget.find;
        if (!mounted || tries == 0 || f.asked != asked || f.query == null) {
          return;
        }
        final laid = widget.lines.value?.paragraphs ?? const [];
        final down = widget.down;
        if (!down.hasClients || laid.isEmpty) return;
        final line = laid.where((p) => p.index == hit.segment).firstOrNull;
        if (line != null && !_onto(line, hit)) return;
        if (line == null) {
          final p = down.position;
          final first = laid.first;
          final top =
              p.pixels +
              first.top +
              (hit.segment - first.index) * first.preferredLineHeight;
          p.jumpTo(
            (top - p.viewportDimension / 2).clamp(
              p.minScrollExtent,
              p.maxScrollExtent,
            ),
          );
        }
        _reveal(hit, asked, tries - 1);
      });

  /// Takes the view onto [hit], on [line] laid out: to its middle, as far
  /// as the text goes, when it's out of sight either way; down from under
  /// the bar when the bar covers it, or with room above the text when
  /// it's at the very top. Whether it scrolled to the middle, to be
  /// looked at again once laid out there.
  bool _onto(CodeLineRenderParagraph line, SegmentHit hit) {
    final p = widget.down.position;
    final at = line.offset + Offset(widget.lines.moved, 0);
    final rects = [
      for (final r in line.getRangeRects(
        TextRange(start: hit.start, end: hit.end),
      ))
        r.shift(at),
    ];
    final box = rects.isEmpty
        ? at & Size(1, line.height)
        : rects.reduce((a, b) => a.expandToInclude(b));
    final across = widget.lines.across;
    if (across.hasClients) {
      final a = across.position;
      if (box.left < 0 || box.right > a.viewportDimension) {
        a.jumpTo(
          (a.pixels + box.left - a.viewportDimension / 2).clamp(
            a.minScrollExtent,
            a.maxScrollExtent,
          ),
        );
        return true;
      }
    }
    if (box.top < 0 || box.bottom > p.viewportDimension) {
      p.jumpTo(
        (p.pixels + box.top - p.viewportDimension / 2).clamp(
          p.minScrollExtent,
          p.maxScrollExtent,
        ),
      );
      return true;
    }
    final cover = _cover();
    final under = rects.where((r) => cover?.overlaps(r) ?? false);
    if (cover == null || under.isEmpty) return false;
    final to = p.pixels - (cover.bottom - under.map((r) => r.top).reduce(min));
    if (to >= p.minScrollExtent) {
      p.jumpTo(to);
    } else {
      widget.find.roomAbove.value = true;
      p.jumpTo(p.minScrollExtent);
    }
    return false;
  }

  /// What the bar covers, a little around it, where the editor's lines
  /// are drawn (its text area's top left at 0, 0).
  Rect? _cover() {
    final bar = _bar.currentContext?.findRenderObject();
    final gutter = widget.gutter.currentContext?.findRenderObject();
    if (bar is! RenderBox || gutter is! RenderBox || !gutter.hasSize) {
      return null;
    }
    final origin = gutter.localToGlobal(Offset(gutter.size.width, 0));
    return (bar.localToGlobal(Offset.zero) & bar.size)
        .inflate(4)
        .shift(-origin);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.find,
    builder: (context, _) => widget.find.query == null
        ? const SizedBox.shrink()
        : FindBar(widget.find, key: _bar, hint: 'Find in the file'),
  );
}
