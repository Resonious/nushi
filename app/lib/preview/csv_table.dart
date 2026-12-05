import 'dart:async';
import 'dart:math';

import 'package:find/find.dart';
import 'package:flutter/rendering.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/preview/csv_cells.dart';
import 'package:nushi/preview/preview_find.dart';
import 'package:nushi/theme/theme.dart';

/// A CSV file as a table: its first row the header, then up to
/// [CsvTable.rows] rows (saying so when there are more), each column as
/// wide as its longest cell, up to 40 characters; wider than the pane, it
/// scrolls sideways. Under a [FindSlot] (the Files pane's) ⌘F finds in
/// every cell of the file, the header's too, though only the rows shown
/// are built and those in sight laid out: the records are read for it a
/// slice at a time once the bar opens ([CsvCells]), and searched as a
/// read-only source's lines are ([SlicedFind], ADR 0152). A match cut off
/// by its cell's ellipsis tints the cell; the bar says when the current
/// one is in a row the table doesn't show.
class CsvTable extends StatefulWidget {
  const new(this.text, {super.key, this.padding});

  /// How many rows under the header show.
  static const rows = 500;

  final String text;
  final EdgeInsets? padding;

  @override
  State<CsvTable> createState() => _CsvTableState();
}

/// A match in a table: its row (0 the header), its cell and its
/// characters there.
typedef _CellHit = ({int row, int cell, int start, int end});

/// How many characters a step of reading the records takes: a slice
/// holds many.
const int _readStep = 1 << 14;

class _CsvTableState extends State<CsvTable> with FindInSlot<CsvTable> {
  late (List<List<String>>, int) _csv = _parse();
  (List<List<String>>, int) _parse() =>
      parseCsv(widget.text, keep: CsvTable.rows + 1);

  @override
  void didUpdateWidget(CsvTable old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _csv = _parse();
      _reading.cancel();
      _cells = null;
      // The find looks in the new cells, once this build is done.
      if (find?.query != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _look(_sliced?.query.typed ?? '');
        });
      }
    }
  }

  final _across = ScrollController();
  final _down = ScrollController();

  /// The find's search of every cell and the matches it keeps; the cells,
  /// read once the bar first opens on this text (null till then), and
  /// their reading; the last ask brought into view; whether the table
  /// starts below the bar, for a match in its first rows.
  SlicedFind? _sliced;
  CsvCells? _cells;
  final _reading = Slices();
  int _shownAsk = -1;
  bool _roomAbove = false;

  @override
  LaterFind makeFind() {
    final f = LaterFind();
    _sliced = SlicedFind(
      f,
      key: (cells, segment, start) {
        final (row, cell) = (cells as CsvCells).place(segment);
        return '$row:$cell:$start';
      },
    );
    return f;
  }

  @override
  void dispose() {
    // What's still going would tell the find, disposed below.
    _reading.cancel();
    _sliced?.cancel();
    _across.dispose();
    _down.dispose();
    super.dispose();
  }

  @override
  void findChanged() {
    final f = find!;
    final q = f.query ?? '';
    if (f.query == null) _roomAbove = false;
    if (f.query != null && _cells == null) _read();
    if (q != _sliced?.query.typed) _look(q);
    setState(() {}); // the cells' marks
    _showCurrent();
  }

  /// Looks for [typed] in every cell; until they're all read the bar
  /// waits, and the search starts once they are.
  void _look(String typed) {
    if (_cells == null && find?.query != null) _read();
    final cells = _cells;
    _sliced?.look(cells != null && cells.done ? cells : null, Query(typed));
  }

  /// Reads the records into cells, a slice at a time from now, then looks
  /// for what's typed meanwhile, on a turn of its own so no turn both
  /// reads and searches a slice.
  void _read() {
    final cells = _cells = CsvCells(widget.text);
    final steps = max(1, (cells.size / _readStep).ceil());
    _reading.run(
      steps,
      (k) {
        cells.readTo((k + 1) * _readStep);
        return _readStep;
      },
      () => Timer.run(() {
        final s = _sliced;
        if (!mounted || !identical(cells, _cells) || s == null) return;
        // Looked in already: the reading ended on the key that looked.
        if (identical(s.haystack, cells)) return;
        if (find?.query != null && !s.query.isEmpty) _look(s.query.typed);
      }),
    );
  }

  /// The current match, where the table has it, if any.
  _CellHit? _current() {
    final cells = _cells;
    final hit = _sliced?.current;
    if (cells == null || hit == null || hit.segment >= cells.length) {
      return null;
    }
    final (row, cell) = cells.place(hit.segment);
    return (row: row, cell: cell, start: hit.start, end: hit.end);
  }

  /// Whether row [row] (0 the header) is one the table shows.
  bool _shows(int row) => row < _csv.$1.length;

  /// The bar's line under it: the current match's row when the table
  /// doesn't show it.
  String? _note() {
    final hit = _current();
    if (hit == null || _shows(hit.row) || find?.query == null) return null;
    return 'In row ${hit.row}, not shown in the table.';
  }

  /// Cell [c] of row [r]'s matches, as its [LineHits] paints them: found
  /// in the cell itself, with the find's query.
  List<LineHit> _cellHits(int r, int c, String text) {
    final f = find;
    final s = _sliced;
    if (f == null || s == null || f.query == null || s.query.isEmpty) {
      return const [];
    }
    final now = _current();
    return [
      for (final (start, end) in s.query.hitsIn(text))
        (
          start: start,
          end: end,
          now:
              now != null &&
              now.row == r &&
              now.cell == c &&
              now.start == start,
        ),
    ];
  }

  void _showCurrent() {
    final f = find;
    if (f == null || f.query == null || f.asked == _shownAsk) return;
    // Its matches still coming: once they have.
    if (f is LaterFind && f.looking) return;
    _shownAsk = f.asked;
    final hit = _current();
    // A row the table doesn't show: the bar says where it is.
    if (hit == null || !_shows(hit.row)) return;
    _reveal(hit, 30);
  }

  /// Takes the table to [hit]: the header's sideways only; a row's, once
  /// it's laid out, onto the match ([revealFound]), until then near it.
  void _reveal(_CellHit hit, int tries) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return; // closed meanwhile: its context is gone
        final view = context.findRenderObject();
        if (!mounted || tries == 0 || view is! RenderBox) return;
        RenderParagraph? p;
        if (hit.row == 0) {
          if (_header.currentContext?.findRenderObject() case final h?) {
            p = hitParagraphIn(h, hit.cell);
          }
          if (p != null) p.showOnScreen(rect: _rectOf(p, hit));
          return;
        }
        final s = _sliverOf(_list.currentContext?.findRenderObject());
        if (s == null || s.firstChild == null || !_down.hasClients) return;
        for (var c = s.firstChild; c != null; c = s.childAfter(c)) {
          if (s.indexOf(c) != hit.row - 1) continue;
          p = hitParagraphIn(c, hit.cell);
          if (p == null || !p.hasSize) return;
          final r = revealFound(
            scroll: _down,
            box: p,
            rect: _rectOf(p, hit),
            view: view,
            roomAbove: _roomAbove,
          );
          if (r == Revealed.needsRoom) {
            setState(() => _roomAbove = true);
            _reveal(hit, tries - 1);
          }
          return;
        }
        final first = s.firstChild!;
        final each = first.size.height;
        final pos = _down.position;
        pos.jumpTo(
          ((hit.row - 1) * each - pos.viewportDimension * 0.3).clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          ),
        );
        _reveal(hit, tries - 1);
      });

  static Rect _rectOf(RenderParagraph p, _CellHit hit) {
    final boxes = hitBoxes(p, hit.start, hit.end);
    return boxes.isEmpty
        ? Offset.zero & p.size
        : boxes.reduce((a, b) => a.expandToInclude(b));
  }

  static RenderSliverMultiBoxAdaptor? _sliverOf(RenderObject? root) {
    RenderSliverMultiBoxAdaptor? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderSliverMultiBoxAdaptor) {
        found = o;
      } else {
        o.visitChildren(visit);
      }
    }

    if (root != null) visit(root);
    return found;
  }

  final GlobalKey _header = GlobalKey();
  final GlobalKey _list = GlobalKey();

  @override
  Widget build(BuildContext context) =>
      FindFrame(find: find, note: _note, child: _table(context));

  Widget _table(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final colors = findColors(t);
    final (rows, total) = _csv;
    if (rows.isEmpty) {
      return Center(
        child: Text('An empty file.', style: theme.ui(t.textSecondary)),
      );
    }
    final style = theme.code(t.text, size: 12);
    final head = style.copyWith(fontWeight: FontWeight.w600);
    final columns = rows.map((r) => r.length).reduce(max);
    final zero = TextPainter(
      text: TextSpan(text: '0', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final char = zero.width;
    zero.dispose();
    final widths = [
      for (var c = 0; c < columns; c++)
        rows
                    .map((r) => c < r.length ? r[c].length : 0)
                    .reduce(max)
                    .clamp(3, 40) *
                char +
            // The padding, and a character's slack (the header is bold).
            20 +
            char,
    ];
    final width = widths.fold(0.0, (a, w) => a + w);
    final pad = widget.padding ?? EdgeInsets.zero;
    Widget row(int r, TextStyle style, {Key? key}) {
      final cells = rows[r];
      final header = r == 0;
      return DecoratedBox(
        key: key,
        decoration: BoxDecoration(
          color: header ? t.raised : null,
          border: Border(bottom: BorderSide(color: t.line)),
        ),
        child: Row(
          children: [
            for (var c = 0; c < columns; c++)
              SizedBox(
                width: widths[c],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: LineHits(
                    hits: _cellHits(r, c, c < cells.length ? cells[c] : ''),
                    colors: colors,
                    child: Text(
                      c < cells.length ? cells[c] : '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final body = rows.length - 1;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        pad.left,
        pad.top + (_roomAbove ? FindBar.height : 0),
        pad.right,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (total - 1 > body)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'The first $body rows of ${total - 1}.',
                style: theme.ui(t.textMuted, size: 12),
              ),
            ),
          Expanded(
            child: Scrollbar(
              controller: _across,
              child: SingleChildScrollView(
                controller: _across,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  child: SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        row(0, head, key: _header),
                        Expanded(
                          child: ListView.builder(
                            key: _list,
                            controller: _down,
                            padding: EdgeInsets.only(bottom: pad.bottom),
                            itemCount: body,
                            itemBuilder: (context, i) => row(i + 1, style),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
