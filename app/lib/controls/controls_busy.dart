part of 'controls.dart';

// A press whose handler returns a Future (ADR 0153): the control takes no
// second press until it ends, keeps its pressed tint meanwhile
// ([ControlLook.running]), and shows a spinner in its content's place
// past [Waits.loading] ([ControlLook.busy]); both drawn only while its
// route is the top one, so nothing looks pressed or busy behind a dialog
// its handler is waiting on.
// An uncaught error is shown as `tryOrShow` shows it. A handler that
// returns nothing costs what it did: no timer, no rebuild.

/// One press's call, from its start to its end: [busy] once it has run
/// [Waits.loading], when it tells `changed`.
final class _Run {
  new(VoidCallback changed) {
    _wait = Timer(Waits.loading, () {
      busy = true;
      changed();
    });
  }

  bool busy = false;
  late final Timer _wait;

  void end() => _wait.cancel();
}

/// The presses still running that share a guard by key
/// (`Pressable.guard`): every control with that key takes no press, and
/// draws the press as running and busy, until its call ends, wherever it
/// is (an action's link, pill and menu row) and whichever of them was
/// pressed, a row that a lazy list built anew included. [RunningHost]
/// keeps one for the window.
class Running extends ChangeNotifier {
  final _runs = <Object, _Run>{};
  bool _disposed = false;

  /// The window's, without making [context] depend on it.
  static Running? _find(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_RunningScope>()?.notifier;

  /// The window's, [context] rebuilt as a press starts or ends in it.
  static Running? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RunningScope>()?.notifier;

  /// The window's, if it keeps one: for a press no control makes (a
  /// menu's pick, a key: `runAction`), taken before the opener can go.
  static Running? maybeOf(BuildContext context) => _find(context);

  /// Whether a press keyed [key] is running.
  bool has(Object key) => _runs.containsKey(key);

  /// Holds [key] running, as a control's press would, until what it
  /// returns is called: the controls guarded by it take no press and show
  /// it running meanwhile.
  VoidCallback hold(Object key) {
    final run = _start(key);
    return () => _end(key, run);
  }

  _Run _start(Object key) {
    final run = _runs[key] = _Run(_changed);
    _changed();
    return run;
  }

  void _end(Object key, _Run run) {
    run.end();
    if (_runs[key] != run) return;
    _runs.remove(key);
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final r in _runs.values) {
      r.end();
    }
    _runs.clear();
    super.dispose();
  }
}

/// Keeps the window's [Running] for the controls below it (the app's and
/// the phone's, beside their toasts). Without one a `guard` is the
/// control's own.
class RunningHost extends StatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  State<RunningHost> createState() => _RunningHostState();
}

class _RunningHostState extends State<RunningHost> {
  final _running = Running();

  @override
  void dispose() {
    _running.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _RunningScope(notifier: _running, child: widget.child);
}

class _RunningScope extends InheritedNotifier<Running> {
  const new({required super.notifier, required super.child});
}

/// [Pressable]'s presses: [_pressed] calls its handler, and a Future it
/// returns makes it running until that ends.
mixin _Presses on State<Pressable> {
  _Run? _own;

  /// The registry its [Pressable.guard] is kept in, when it has one.
  Running? _shared(BuildContext context, {bool depend = false}) {
    if (widget.guard == null) return null;
    return depend ? Running._of(context) : Running._find(context);
  }

  /// Its press's run, if one is running: by its guard's key when the
  /// window keeps them, else its own.
  _Run? _runOf(Running? shared) => switch ((shared, widget.guard)) {
    (final r?, final key?) => r._runs[key],
    _ => _own,
  };

  /// A click, Enter or Space: nothing while a press runs; else the
  /// handler, and if it returns a Future, running until that ends.
  void _pressed() {
    final shared = _shared(context);
    if (_runOf(shared) != null) return;
    final r = widget.onTap?.call();
    if (r is! Future) return;
    final VoidCallback end;
    if ((shared, widget.guard) case (final s?, final key?)) {
      final run = s._start(key);
      end = () => s._end(key, run);
    } else {
      final run = _own = _Run(_changed);
      setState(() {});
      end = () => _ended(run);
    }
    unawaited(tryOrShow(context, () => r).whenComplete(end));
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _ended(_Run run) {
    run.end();
    if (_own != run) return;
    _own = null;
    _changed();
  }

  @override
  void dispose() {
    _own?.end();
    super.dispose();
  }

  /// (running, busy) as it's drawn: either only while its route, if it
  /// has one, is the top one (nothing pressed or busy behind a dialog its
  /// handler opened), or as [ShowLook] forces it. The guard holds either
  /// way.
  (bool, bool) _runLook(BuildContext context, {required bool shownBusy}) {
    if (shownBusy) return (true, true);
    final run = _runOf(_shared(context, depend: true));
    if (run == null) return (false, false);
    final top = ModalRoute.isCurrentOf(context) ?? true;
    return (top, top && run.busy);
  }
}

/// [face] as a busy control draws it: laid out as ever but unseen (a
/// screen reader still hears it), and the app's [Spinner] in [ink],
/// [size] square, over its place at [at] (its centre unless told), so
/// the control keeps its size to the pixel. Else [face] itself.
Widget busyFace(
  ControlLook look,
  Widget face, {
  required Color ink,
  double size = 14,
  AlignmentGeometry at = Alignment.center,
}) {
  if (!look.busy) return face;
  return Stack(
    fit: StackFit.passthrough,
    children: [
      Opacity(opacity: 0, alwaysIncludeSemantics: true, child: face),
      Positioned.fill(
        child: Align(
          alignment: at,
          child: SizedBox.square(
            dimension: size,
            child: Spinner(color: ink),
          ),
        ),
      ),
    ],
  );
}
