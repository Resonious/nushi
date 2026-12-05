import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:nushi/controls/toast.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';

/// Tells [SlowToast]s that a route came or went in a window's navigator,
/// so one waiting under a dialog shows again once it's closed. The app's
/// and the phone's navigators each have one.
class RouteMoves extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _moved._tell();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _moved._tell();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _moved._tell();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _moved._tell();
}

class _Moved extends ChangeNotifier {
  void _tell() => notifyListeners();
}

final _moved = _Moved();

/// The route a press made from [context] acts from: its own, or, from
/// above the routes (the window's keys, the menu bar), the top one.
Route<Object?>? pressRoute(BuildContext context) {
  if (ModalRoute.of(context) case final route?) return route;
  Route<Object?>? top;
  // popUntil hands its test the top route present first and pops none
  // when the test holds: a read of the top, which the Navigator has no
  // getter for.
  Navigator.maybeOf(context)?.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// A call's spinner toast, for a call nothing else shows running (ADR
/// 0153): [words] with the [Spinner] once the call has run [Waits.slow],
/// shown only while [route] is the top one, so it never sits over a
/// dialog or picker the call opened and waits on, the user's to answer;
/// back past [Waits.slow] again if the call goes on once that's closed.
/// [end] takes it away.
class SlowToast {
  new(this._toasts, this.words, {this.route, this.unnamed}) {
    _moved.addListener(_check);
    _check();
  }

  final Toasts? _toasts;
  final String words;

  /// The label of a press that has no running words of its own: showing
  /// for it fails a debug assert (PressPlace.run).
  final String? unnamed;
  final Route<Object?>? route;
  Timer? _wait;
  VoidCallback? _close;
  bool _ended = false;

  /// Whether it has shown, at any time.
  bool shown = false;

  /// Whether it shows now.
  bool get showing => _close != null;

  /// Whether nothing is over its route: no route, the top one, or one
  /// gone, which nothing waits on any more.
  bool get _top {
    final r = route;
    return r == null || !r.isActive || r.isCurrent;
  }

  void _check() {
    if (_ended) return;
    // Nowhere to show it any more (the window that asked is gone): a call
    // that never ends keeps nothing waiting on routes it can't see.
    if (!(_toasts?.mounted ?? false)) return end(hide: false);
    if (!_top) {
      _wait?.cancel();
      _wait = null;
      _hide();
    } else if (_close == null && _wait == null) {
      _wait = Timer(Waits.slow, _show);
    }
  }

  void _show() {
    _wait = null;
    if (_ended || !_top) return;
    // A debug build's failure, reported as Flutter reports one (the timer
    // it runs in has no caller to throw to); the label shows meanwhile.
    assert(() {
      if (unnamed case final label?) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: AssertionError(
              '"$label" waited with no running words: give it running: '
              'what is happening ("Archiving…"), or empty for none (ADR '
              '0153)',
            ),
            library: 'nushi',
          ),
        );
      }
      return true;
    }(), 'reports a wait with no words');
    shown = true;
    _close = _toasts?.show(
      (_) => ToastLine(words, leading: const Spinner()),
      replace: true,
      duration: const Duration(minutes: 5),
    );
  }

  void _hide() {
    _close?.call();
    _close = null;
  }

  /// Ends it: its wait, and the toast if [hide] (else what replaces it,
  /// an answer or a failure, takes its place).
  void end({bool hide = true}) {
    if (_ended) return;
    _ended = true;
    _moved.removeListener(_check);
    _wait?.cancel();
    if (hide) _hide();
  }
}
