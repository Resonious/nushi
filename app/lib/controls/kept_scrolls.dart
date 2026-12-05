import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';

import 'package:nushi/run_state.dart';
import 'package:nushi/settings/settings.dart';

// Where plain lists and pages were scrolled, kept across launches (ADR
// 0027's amendment of 2026-12-02): an update quits the app, and the page
// that showed opens again where it was scrolled. Only what shows as the
// app goes to the back or quits is kept, by a page's name (a Settings
// page's title, a pull request's `host owner/name number`): a pixel
// offset, which suits a list of cards and rows; a diff or a transcript
// keeps a line or an item instead.

/// How many pages' places are kept, and the farthest offset kept.
const scrollsMost = 20;
const scrollFarthest = 1e6;

/// How long a page's kept place waits for its rows: one whose list is
/// read after a moment still comes back there; past it, rows that come in
/// later don't move it.
const _waitsFor = Duration(seconds: 3);

/// The pages whose place from the last launch was put back, or given up
/// for a scroll: once a run, as the place is the last launch's.
final Set<String> _done = runSet();

/// The [KeptScroll]s of the pages showing.
final Set<KeptScroll> _live = runSet();

/// A page's scroll, kept by [page] across launches: the first time the
/// page shows in a run, it opens where it was as the last launch ended,
/// clamped to its length (unless a scroll moves it first, or the page
/// already has its place in this run). A page that has its own controller
/// makes this one instead; one without takes [keptScroll].
class KeptScroll extends ScrollController {
  new(this.page) {
    _live.add(this);
  }

  /// The page's name, unique among the window's pages.
  final String page;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _KeptPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
    page: page,
    want: _done.contains(page) ? null : scrollsKept.value[page],
  );

  /// Where the page stands now, or where it's still to go.
  double? get _at {
    for (final p in positions.whereType<_KeptPosition>()) {
      if (p.want case final w?) return w;
      if (p.hasPixels) return p.pixels;
    }
    // Not laid out yet: the last launch's place, unless taken.
    return _done.contains(page) ? null : scrollsKept.value[page];
  }

  @override
  void dispose() {
    _live.remove(this);
    super.dispose();
  }
}

class _KeptPosition extends ScrollPositionWithSingleContext {
  new({
    required super.physics,
    required super.context,
    required this.page,
    required this.want,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  final String page;

  /// The place to put back; null once it's there or given up.
  double? want;

  final _since = Stopwatch()..start();

  void _settle() {
    if (want == null) return;
    want = null;
    _done.add(page);
  }

  // The page's own place in this run (a list's PageStorage) stands.
  @override
  void restoreScrollOffset() {
    super.restoreScrollOffset();
    if (hasPixels) _settle();
  }

  // Laid out: at the place as far as the page reaches, laid out again
  // there before it shows; once the page reaches it, or the wait is over,
  // it's there.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (_since.elapsed > _waitsFor) _settle();
    if (want case final w?) {
      final to = w.clamp(minScrollExtent, maxScrollExtent);
      if (to >= w) _settle();
      if ((pixels - to).abs() > 0.5) {
        correctPixels(to);
        return false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }

  // A scroll, by hand or by the page (a row brought into view): the place
  // it goes to wins.
  @override
  double setPixels(double newPixels) {
    _settle();
    return super.setPixels(newPixels);
  }

  @override
  void forcePixels(double value) {
    _settle();
    super.forcePixels(value);
  }
}

/// [child], whose scroll view has no controller of its own, with its
/// scroll kept by [page] ([KeptScroll]): handed to it as its primary
/// controller, which only the first vertical scroll view under it takes.
/// None kept when [page] is null.
Widget keptScroll(String? page, Widget child) => page == null
    ? child
    : _KeptScrollScope(key: ValueKey(('kept scroll', page)), page, child);

class _KeptScrollScope extends StatefulWidget {
  const new(this.page, this.child, {super.key});

  final String page;
  final Widget child;

  @override
  State<_KeptScrollScope> createState() => _KeptScrollScopeState();
}

class _KeptScrollScopeState extends State<_KeptScrollScope> {
  late final _scroll = KeptScroll(widget.page);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PrimaryScrollController(
    controller: _scroll,
    automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
    child: widget.child,
  );
}

/// Keeps where each page showing stands ([scrollsKept]), as the app goes
/// to the back or quits: those alone, none at its top; one save, none when
/// nothing moved.
void keepScrolls() {
  final now = <String, double>{
    for (final s in _live)
      if (s._at case final at?
          when at > 0 && at <= scrollFarthest && s.page.length <= 1024)
        s.page: at,
  };
  final kept = Map.fromEntries(
    now.entries.skip(now.length > scrollsMost ? now.length - scrollsMost : 0),
  );
  if (!mapEquals(kept, scrollsKept.value)) scrollsKept.value = kept;
}
