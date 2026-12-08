import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/editor/syntax.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/markdown/markdown.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/preview/preview_find.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/copy_selection_area.dart';
import 'package:nushi/transcript/rail.dart';

// A Markdown preview's outline (ADR 0106), as Claude's desktop app has it:
// a rail of dashes left of the text, one for each heading, the current
// section's long and in the accent; its menu lists the headings by name and
// a pick scrolls there. Each heading carries a mark where it starts
// (`StreamingMarkdown.headingMark`), which tells the outline its level, its
// name and where it stands. The text's parse gives the rail its entries
// before the first layout, so the text stands where it stays from its first
// frame.

/// The widest the rendered text gets.
const markdownWidth = 760.0;

/// Below this wide the preview's text keeps a narrower margin for the rail.
const outlineNarrowBelow = 480.0;

/// The most levels an outline indents (0, 1, 2), so the rail stays narrow.
const _deepest = 2;

/// Rendered Markdown that scrolls, with its outline's rail when it has two
/// headings or more: [text] as [AgentMarkdown] draws it, [images] its
/// images, in [padding] (its left grown for the rail). Under a [FindSlot]
/// (the Files pane's) ⌘F finds in its text as the transcript's find does
/// ([TextMarks]), its bar at the top right.
class OutlinedMarkdown extends StatefulWidget {
  const new(
    this.text, {
    required this.images,
    required this.padding,
    super.key,
  });

  final String text;
  final Widget Function(Uri uri, String? alt) images;
  final EdgeInsets padding;

  @override
  State<OutlinedMarkdown> createState() => _OutlinedMarkdownState();
}

/// A heading's mark, in its text where it starts; it says where it is to
/// the outline around it.
class _Mark extends StatefulWidget {
  const new(this.level, this.title);

  final int level;
  final String title;

  @override
  State<_Mark> createState() => _MarkState();
}

class _MarkState extends State<_Mark> {
  _OutlinedMarkdownState? _outline;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final outline = context
        .dependOnInheritedWidgetOfExactType<_Scope>()
        ?.outline;
    if (outline == _outline) return;
    _outline?._remove(this);
    _outline = outline?.._add(this);
  }

  @override
  void didUpdateWidget(_Mark old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level || old.title != widget.title) {
      _outline?._changed();
    }
  }

  @override
  void dispose() {
    _outline?._remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _Scope extends InheritedWidget {
  const new({required this.outline, required super.child});

  final _OutlinedMarkdownState outline;

  @override
  bool updateShouldNotify(_Scope old) => old.outline != outline;
}

class _OutlinedMarkdownState extends State<OutlinedMarkdown>
    with FindInSlot<OutlinedMarkdown> {
  final _scroll = ScrollController();

  /// The find's matches in the text as laid out, its one entry the text;
  /// the last time the find asked for its current one to show; whether
  /// the text starts below the bar, for a match at its very top.
  final _hits = TextMarks(ink: codeOnMark);
  int _shownAsk = -1;
  bool _roomAbove = false;

  @override
  void initState() {
    super.initState();
    _hits.onFound = (marks) {
      find?.found([for (final m in marks) m.key]);
      _showCurrent();
    };
  }

  @override
  void findChanged() {
    final f = find!;
    if (f.query == null && _roomAbove) {
      setState(() => _roomAbove = false);
    }
    if ((f.query ?? '').toLowerCase() == _hits.query) {
      _showCurrent();
    } else {
      setState(() {}); // the build looks for it
    }
  }

  /// Draws the current match as such and, when it was asked for (typed
  /// or stepped to), brings it into view.
  void _showCurrent() {
    final f = find;
    if (f == null) return;
    final marks = _hits.marks;
    final mark = marks.isEmpty ? null : marks[f.at.clamp(0, marks.length - 1)];
    _hits.pick(mark);
    if (f.asked == _shownAsk) return;
    _shownAsk = f.asked;
    if (mark != null) _reveal(mark);
  }

  void _reveal(TextMark mark) {
    final view = _viewport.currentContext?.findRenderObject();
    final (box, rect) = mark.place;
    if (view is! RenderBox || !mounted) return;
    final r = revealFound(
      scroll: _scroll,
      box: box,
      rect: rect,
      view: view,
      roomAbove: _roomAbove,
    );
    if (r == Revealed.needsRoom) {
      setState(() => _roomAbove = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reveal(mark);
      });
    }
  }

  final _marks = <_MarkState>{};
  final ValueNotifier<int> _current = ValueNotifier(0);
  final GlobalKey _viewport = GlobalKey();

  /// The marks in the text's order, and the rail's entries for them (the
  /// text's parse's until the marks are laid out).
  List<_MarkState> _order = const [];
  late List<RailEntry> _entries = _outline(markdownHeadings(widget.text));
  bool _due = false;

  /// The heading picked from the rail's menu, current while the view goes
  /// there (`at` null) and stays where the pick took it, though another
  /// heading is at the top (the last ones, at the text's end).
  ({int index, double? at})? _picked;

  @override
  void didUpdateWidget(OutlinedMarkdown old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _entries = _outline(markdownHeadings(widget.text));
    }
  }

  @override
  void dispose() {
    _hits.dispose();
    _scroll.dispose();
    _current.dispose();
    super.dispose();
  }

  void _add(_MarkState mark) {
    _marks.add(mark);
    _changed();
  }

  void _remove(_MarkState mark) {
    if (_marks.remove(mark)) _changed();
  }

  /// The marks changed: once laid out, the entries are made again.
  void _changed() {
    if (_due) return;
    _due = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _due = false;
      if (mounted) _refresh();
    });
  }

  /// Where [mark] stands in the text, from its top; null when it isn't laid
  /// out.
  double? _top(_MarkState mark) {
    final view = _viewport.currentContext?.findRenderObject();
    final box = mark.context.findRenderObject();
    if (view is! RenderBox || box is! RenderBox || !box.attached) return null;
    if (!_scroll.hasClients) return null;
    return box.localToGlobal(Offset.zero, ancestor: view).dy + _scroll.offset;
  }

  void _refresh() {
    final placed = [
      for (final m in _marks)
        if (_top(m) case final top?) (m, top),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final order = [for (final (m, _) in placed) m];
    final entries = _outline([
      for (final m in order) (m.widget.level, m.widget.title),
    ]);
    final same =
        entries.length == _entries.length &&
        [for (var i = 0; i < entries.length; i++) i]
            .every((i) => entries[i] == _entries[i]);
    _order = order;
    if (!same) setState(() => _entries = entries);
    _follow();
  }

  /// The rail's entries for [headings], each a level and a title: their
  /// depth from the top-most level, or from the next one when a single top
  /// heading leads (a title, as Claude's outline has it), at most
  /// [_deepest].
  static List<RailEntry> _outline(List<(int, String)> headings) {
    if (headings.isEmpty) return const [];
    final levels = [for (final (level, _) in headings) level];
    final top = levels.reduce(min);
    var base = top;
    final tops = levels.where((l) => l == top).length;
    if (tops == 1 && levels.first == top && levels.length > 1) {
      base = levels.skip(1).reduce(min);
    }
    return [
      for (final (i, (level, title)) in headings.indexed)
        RailEntry('$i', title, depth: (level - base).clamp(0, _deepest)),
    ];
  }

  /// Makes the current entry the last heading at or above the view's top
  /// (the first while none is), or the one just picked while the view
  /// goes there or stays there.
  void _follow() {
    if (!_scroll.hasClients || _order.isEmpty) return;
    final offset = _scroll.offset;
    if (_picked case (:final index, :final at)) {
      if (at == null || (offset - at).abs() < 1) {
        _current.value = index;
        return;
      }
      _picked = null;
    }
    final line = offset + widget.padding.top + 1;
    var current = 0;
    for (final (i, m) in _order.indexed) {
      final top = _top(m);
      if (top == null || top > line) break;
      current = i;
    }
    _current.value = current;
  }

  /// Scrolls to the heading picked, its line at the view's top as the
  /// first heading's is at the start, or as far as the text goes; at once
  /// under Reduce Motion.
  Future<void> _pick(String id) async {
    final i = int.tryParse(id);
    if (i == null || i >= _order.length || !_scroll.hasClients) return;
    final top = _top(_order[i]);
    if (top == null) return;
    final p = _scroll.position;
    final to = (top - widget.padding.top).clamp(0.0, p.maxScrollExtent);
    _picked = (index: i, at: null);
    _current.value = i;
    if (reduceMotion(context)) {
      _scroll.jumpTo(to);
    } else {
      await _scroll.animateTo(
        to,
        duration: Motion.standard,
        curve: Motion.settle,
      );
    }
    if (!mounted || _picked?.index != i) return;
    _picked = (index: i, at: _scroll.offset);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final rail = _entries.length >= 2;
      final narrow = box.maxWidth < outlineNarrowBelow;
      final pad = widget.padding;
      // The rail's dashes start where the path line's text does (the
      // padding's left); narrow, nearer the edge, and the text only as far
      // right as their room.
      final railLeft = narrow ? 0.0 : max(0, pad.left - RailFit.wide.inset);
      final textLeft = !rail
          ? pad.left
          : narrow
          ? max(pad.left, 36.0)
          : pad.left + 40;
      // Laid out at a new width, the headings stand elsewhere.
      if (_order.isNotEmpty) _changed();
      final query = find?.query ?? '';
      final colors = findColors(NushiTheme.of(context).t);
      _hits.look(
        query,
        query.isEmpty ? const [] : const ['text'],
        hit: colors.hit,
        now: colors.now,
        edge: colors.edge,
      );
      final top = pad.top + (_roomAbove ? FindBar.height : 0);
      // Filling the pane, as the text's view did on its own: a click below a
      // short text still selects.
      final stack = Stack(
        fit: StackFit.expand,
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (_) {
              _follow();
              return false;
            },
            child: TextMarksScope(
              marks: _hits,
              child: CopySelectionArea(
                child: SingleChildScrollView(
                  key: _viewport,
                  controller: _scroll,
                  padding: pad.copyWith(left: textLeft, top: top),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: markdownWidth,
                      ),
                      child: _Scope(
                        outline: this,
                        child: Marks(
                          entry: 'text',
                          child: AgentMarkdown(
                            widget.text,
                            images: widget.images,
                            headingMark: _Mark.new,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (rail)
            Positioned(
              left: railLeft.toDouble(),
              top: max(0, pad.top - 8),
              child: Rail(
                label: 'Outline',
                entries: _entries,
                current: _current,
                outline: true,
                fit: RailFit.of(textLeft - railLeft),
                // design: a glide to the heading, motion, not work
                onPick: (id) => _pick(id).ignore(),
              ),
            ),
        ],
      );
      return FindFrame(find: find, child: stack);
    },
  );
}
