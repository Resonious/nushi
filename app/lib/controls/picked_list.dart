import 'dart:async';

import 'package:flutter/services.dart';
import 'package:nushi/controls/start_work_row.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/composing.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/motion/motion.dart';

/// What the Jira and GitHub views share, each a list of rows [T] (one
/// picked) with a row's details in the list's place: the state of their
/// loads (ADR 0046), the list's keys (↑↓ or j k pick, ⏎ the details, ⌘⏎
/// Start work), the view's keys (⌘R, Esc back to the list, then closes),
/// the details' back bar, and their sources (Jira's sites, GitHub's
/// hosts) read again when Settings shuts over the view (ADR 0087) or the
/// daemon is back after it was gone. Each view keeps its own calls, what
/// a pick remembers, and what back does to it.
mixin PickedList<W extends StatefulWidget, T> on State<W> {
  /// The daemon the view reads from.
  Daemon get daemon;

  /// The view's name in its focus nodes' and row key's debug labels.
  String get listName;

  /// The rows the keys move through, in order.
  List<T> get keyRows;

  /// Whether [row] is the one picked (the view keeps which).
  bool isPicked(T row);

  /// Picks [row].
  void pick(T row);

  /// Whether a row's details cover the list.
  bool get detailsOpen;

  /// Shows [row]'s details.
  void open(T row);

  /// Back from the details to the list.
  void back();

  /// Reads the view's sources again (Jira's sites, GitHub's hosts), then
  /// the list.
  Future<void> loadSources();

  /// Which ask is the latest: an older one's answer is dropped.
  int asked = 0;

  /// An ask that shows (not the quiet poll) is under way.
  bool loading = false;

  /// Which list shows (the view's key of what it asked), and when the
  /// service said so if it's what the daemon kept from last time (shown
  /// while it's asked).
  String? shown;
  DateTime? cachedAt;

  /// When the last answer came, and whether the quiet poll after it
  /// failed: what shows is then that answer, "as of" its time.
  DateTime? okAt;
  bool failed = false;

  /// The skeleton shows: a load has gone on a while with nothing to show.
  bool get slow => _slow.slow;
  late final _slow = SlowFlag(() => setState(() {}));

  /// The list's focus, which its keys ([onListKey]) are on, and the
  /// view's, which the details take.
  late final listFocus = FocusNode(debugLabel: '$listName list');
  late final viewFocus = FocusNode(debugLabel: '$listName view');

  /// The selected row's, to keep it in view and open its Start work.
  late final GlobalKey<StartWorkRowState> selectedRow = GlobalKey(
    debugLabel: '$listName selected',
  );

  /// Reads the sources again once the daemon is back, when they were asked
  /// for while it was gone: without them the view would say there are none.
  late final sourcesAgain = LoadAgain(daemon, () {
    if (mounted) unawaited(loadSources());
  });

  bool _underSettings = false;

  @override
  void initState() {
    super.initState();
    _underSettings = daemon.settingsOpen != null;
    daemon.addListener(_settingsShut);
  }

  void _settingsShut() {
    final under = daemon.settingsOpen != null;
    if (_underSettings && !under && mounted) unawaited(loadSources());
    _underSettings = under;
  }

  @override
  void dispose() {
    daemon.removeListener(_settingsShut);
    sourcesAgain.cancel();
    _slow.dispose();
    listFocus.dispose();
    viewFocus.dispose();
    super.dispose();
  }

  /// Ask [n], one that shows, begins: the loading look, and the skeleton
  /// past [Waits.loading] while [n] is still the latest and loading.
  void beginLoad(int n) {
    setState(() {
      loading = true;
      _slow.stop();
    });
    _slow.start(still: () => n == asked && loading);
  }

  /// A quiet ask failed: the last answer stays, saying it's from then
  /// (ADR 0046). Call in setState.
  void keepLastAnswer() {
    cachedAt ??= okAt;
    failed = cachedAt != null;
  }

  /// Moves the pick [by] rows, keeping it in view.
  void move(int by) {
    final rows = keyRows;
    if (rows.isEmpty) return;
    final next = (rows.indexWhere(isPicked) + by).clamp(0, rows.length - 1);
    setState(() => pick(rows[next]));
    revealRow(selectedRow, down: by > 0);
  }

  /// ⌘⏎: the selected row's Start work, once it's in view (its menu opens
  /// by it).
  void startWork() => revealRow(
    selectedRow,
    down: true,
    then: () => selectedRow.currentState?.openStart(),
  );

  /// The list back from the details: its focus once it shows, and the
  /// picked row in view where it was scrolled (CardList.keepScrollAs),
  /// above or below it, whichever it is.
  void showList() {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => listFocus.requestFocus(),
    );
    revealRow(
      selectedRow,
      down: true,
      then: () => revealRow(selectedRow, down: false),
    );
  }

  /// A key of the view's own on the list ([onListKey] has the rest):
  /// whether it took it.
  bool listKey(LogicalKeyboardKey k) => false;

  /// The list's keys: ↑↓ (or j k) pick, ⏎ the details, ⌘⏎ Start work, and
  /// the view's own ([listKey]).
  KeyEventResult onListKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    final meta = cmdPressed();
    final rows = keyRows;
    final at = rows.indexWhere(isPicked);
    if (k == LogicalKeyboardKey.enter && at >= 0) {
      meta ? startWork() : open(rows[at]);
    } else if ((k == LogicalKeyboardKey.arrowDown ||
            k == LogicalKeyboardKey.keyJ) &&
        barePressed()) {
      move(1);
    } else if ((k == LogicalKeyboardKey.arrowUp ||
            k == LogicalKeyboardKey.keyK) &&
        barePressed()) {
      move(-1);
    } else if (!listKey(k)) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The view around [child]: ⌘R [refresh], Esc back to the list (then
  /// closes the view), [more] of the view's own, and the view's focus.
  Widget listView({
    required VoidCallback refresh,
    required Widget child,
    Map<ShortcutActivator, VoidCallback> more = const {},
  }) => CallbackShortcuts(
    bindings: {
      const Cmd(LogicalKeyboardKey.keyR): refresh,
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          detailsOpen ? back() : daemon.back(),
      ...more,
    },
    child: Focus(
      focusNode: viewFocus,
      onKeyEvent: leaveComposingKeys, // not Esc's Back while composing
      child: child,
    ),
  );

  /// The details' bar: the way back to the list, which [to] names.
  Widget backBar(String to) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
    child: Row(
      children: [
        IconTap(Icons.arrow_back, tooltip: withKey(to, 'Esc'), onTap: back),
      ],
    ),
  );
}
