import 'dart:async';

import 'package:diff_view/diff_view.dart';
import 'package:flutter/widgets.dart';

import 'package:nushi/motion/motion.dart' show Waits;
import 'package:nushi/run_state.dart';

// Where a diff was read, kept across launches as an anchor by content, a
// line of the file, never a pixel offset (ADR 0027's amendment of
// 2026-12-02, like the transcript's in ADR 0154). The Changes view and a
// pull request's Files changed each show one file's diff at a time: each
// wraps it in a [DiffPlaceScope], and the diff tells it when it shows and
// leaves ([diffShown], [diffLeft]). All the rest lives here.

/// Where a diff was read: the line of [side] (from 0) whose row was at
/// the view's top, and where that row began below the view's top ([y],
/// logical pixels; at most 0, as the row starts at or above the top).
@immutable
final class DiffPlace {
  const new(this.side, this.line, this.y);

  final PaneSide side;
  final int line;
  final double y;

  /// The longest line number kept: past it a saved value is nonsense.
  static const int most = 1 << 30;

  /// What's saved: `[side, line, y]`, the old side 0, the new 1.
  List<Object> get json => [side.index, line, (y * 10).round() / 10];

  /// [saved] read: null unless it's what [json] writes.
  static DiffPlace? read(Object? saved) => switch (saved) {
    [final int s, final int line, final num y]
        when (s == 0 || s == 1) &&
            line >= 0 &&
            line <= most &&
            y <= 0 &&
            y > -10000 =>
      DiffPlace(PaneSide.values[s], line, y.toDouble()),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is DiffPlace &&
      other.side == side &&
      other.line == line &&
      other.y == y;

  @override
  int get hashCode => Object.hash(side, line, y);
}

/// A file's diff and where it was read: what an owner of a diff (a chat's
/// Changes view, a pull request's Files changed) keeps.
typedef DiffAt = ({String path, DiffPlace place});

/// Where [c]'s view is read now: null at its start, or while it isn't
/// laid out.
DiffPlace? placeIn(DiffViewController c) {
  // Side by side, the pane last scrolled (an added file's old pane is
  // empty: the other); else the unified column.
  final pane = c.geometry(c.master).rowCount == 0 ? c.master.other : c.master;
  final split = c.scroll(pane);
  final unified = !split.hasClients;
  final s = unified ? c.unifiedScroll : split;
  if (!s.hasClients || !s.position.hasContentDimensions) return null;
  final g = unified ? c.unifiedGeometry : c.geometry(pane);
  final p = s.position;
  if (g.rowCount == 0 || p.pixels <= 0) return null;
  final hit = g.index.hit(p.pixels).slot;
  final row = g.nextVisibleRow(hit < g.rowCount ? hit : g.rowCount - 1);
  if (row < 0 || row >= g.rowCount) return null;
  final side = unified ? c.unifiedRows.textSideAt(row) : pane;
  final line = unified ? c.unifiedRows.lineAt(side, row) : row;
  if (line < 0) return null;
  final y = g.topOfRow(row) - p.pixels;
  return DiffPlace(side, line, y > 0 ? 0 : y);
}

/// The diff each owner shows now, and where each was left: the last
/// read as it left, or put back from the last launch until it shows.
final Map<Object, (String, DiffViewController)> _shown = runMap();
final Map<Object, DiffAt> _left = runMap();

/// Which owner each diff shown is of, as [diffShown] found it.
final _ownerOf = Expando<Object>('diff owner');

/// Where [owner]'s diff is read: the one showing, else where it was left
/// in this run or the last.
DiffAt? diffAtOf(Object owner) {
  if (_shown[owner] case (final path, final c)) {
    if (placeIn(c) case final place?) return (path: path, place: place);
    return null;
  }
  return _left[owner];
}

/// Puts back [at], kept from the last launch, for [owner]'s diff to open
/// at when its file shows; unless a place was noted in this run.
void putBackDiff(Object owner, DiffAt at) => _left[owner] ??= at;

/// Forgets [owner]'s places (a test's fresh start, an owner gone).
void forgetDiffPlace(Object owner) {
  _left.remove(owner);
  _shown.remove(owner);
}

/// A diff that shows a file whose place is kept for [owner]: a diff inside
/// it opens where [owner]'s was left on that file. While a place from the
/// last launch is being put back the diff is laid out unseen, so it shows
/// first where it was read; [Waits.handover] at most.
class DiffPlaceScope extends StatefulWidget {
  const new({
    required this.owner,
    required this.path,
    required this.child,
    super.key,
  });

  /// Whose diff it is: a chat (`ChatState`), a pull request's key.
  final Object owner;

  /// The file it shows.
  final String path;
  final Widget child;

  @override
  State<DiffPlaceScope> createState() => _DiffPlaceScopeState();
}

class _DiffPlaceScopeState extends State<DiffPlaceScope> {
  bool _hidden = false;
  Timer? _cap;

  @override
  void initState() {
    super.initState();
    if (_left[widget.owner]?.path == widget.path) {
      _hidden = true;
      _cap = Timer(Waits.handover, _show);
    }
  }

  /// The diff was placed (or never will be): it shows.
  void _show() {
    _cap?.cancel();
    if (mounted && _hidden) setState(() => _hidden = false);
  }

  @override
  void dispose() {
    _cap?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Scope(
    this,
    child: Opacity(opacity: _hidden ? 0 : 1, child: widget.child),
  );
}

class _Scope extends InheritedWidget {
  const new(this.state, {required super.child});

  final _DiffPlaceScopeState state;

  @override
  bool updateShouldNotify(_Scope old) => false;
}

/// [c], the diff of a [DiffPlaceScope] around [context], shows: from now on
/// its owner's place is read from it, and the place kept for its file is
/// put back, once. None around it: nothing to do.
void diffShown(BuildContext context, DiffViewController c) {
  final scope = context.getInheritedWidgetOfExactType<_Scope>()?.state;
  if (scope == null) return;
  final DiffPlaceScope(:owner, :path) = scope.widget;
  _ownerOf[c] = owner;
  _shown[owner] = (path, c);
  final kept = _left[owner];
  // Shown from the frame after the next: this may run while building.
  void show() => WidgetsBinding.instance.addPostFrameCallback(
    (_) => WidgetsBinding.instance.addPostFrameCallback((_) => scope._show()),
  );
  if (kept == null || kept.path != path) return show();
  _left.remove(owner);
  final DiffPlace(:side, :line, :y) = kept.place;
  // Made after the first frame that lays the diff out; the callbacks
  // above run after diff_view's.
  c.jumpToLine(side, line, viewportY: y);
  show();
}

/// [c] leaves (another file shows, the view goes): where it was read is
/// its owner's place on its file until a diff shows again.
void diffLeft(DiffViewController? c) {
  final owner = c == null ? null : _ownerOf[c];
  if (c == null || owner == null) return;
  final (path, shown) = _shown[owner] ?? ('', null);
  if (!identical(shown, c)) return;
  _shown.remove(owner);
  if (placeIn(c) case final place?) {
    _left[owner] = (path: path, place: place);
  } else {
    _left.remove(owner);
  }
}
