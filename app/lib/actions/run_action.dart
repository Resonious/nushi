import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:nushi/actions/acts.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/slow_toast.dart';
import 'package:nushi/controls/toast.dart';
import 'package:nushi/daemon/errors.dart';
import 'package:nushi/motion/motion.dart' show Waits;

// A press with no control left on screen to show it (a menu's pick, ⌘K's
// row, the menu bar, a key), ADR 0153: one guard by key, its error shown,
// and a spinner toast past Waits.slow in the control's place.

/// Where such a press reports: the window's [toasts], its [running]
/// presses and the [route] it was made from, taken when its row is built
/// or its menu opened, since what opened it may be gone by the pick.
final class PressPlace {
  const new(this.toasts, this.running, this.route);

  /// [context]'s, read now.
  new of(BuildContext context)
    : toasts = Toasts.maybeOf(context),
      running = Running.maybeOf(context),
      route = pressRoute(context);

  final Toasts? toasts;
  final Running? running;
  final Route<Object?>? route;

  /// Runs [call]: nothing while a press keyed [guard] runs (a control's
  /// with that key, or this place's); a Future it returns holds [guard]
  /// until it ends, says [running] with a spinner past [Waits.slow] while
  /// [route] is the top one (none for empty: what it does says it), and
  /// shows its error in the spinner's place. A call that returns nothing
  /// costs nothing more. One that waits that long with no [running] fails
  /// a debug assert: its words are what's happening ("Archiving…"), which
  /// its [label] ("Archive") is not; a release build says the label then.
  void run(
    FutureOr<void> Function() call, {
    Object? guard,
    String? running,
    String label = '',
  }) {
    final runs = this.running;
    if (guard != null && (runs?.has(guard) ?? false)) return;
    final FutureOr<void> r;
    try {
      r = call();
    } on Object catch (e) {
      showFailure(toasts, errorText(e));
      return;
    }
    if (r is! Future<void>) return;
    final end = guard == null ? null : runs?.hold(guard);
    final say = running != null && running.isEmpty
        ? null
        : SlowToast(
            toasts,
            running ?? runningWords(label),
            route: route,
            unnamed: running == null ? label : null,
          );
    unawaited(
      r
          .then<void>(
            (_) {},
            onError: (Object e) {
              // In the spinner's place.
              showFailure(toasts, errorText(e), replace: true);
            },
          )
          .whenComplete(() {
            say?.end();
            end?.call();
          }),
    );
  }
}

/// Runs [a] from where no control shows it (⌘K, the menu bar, a key, a
/// menu's row), [context] where it was asked: as [PressPlace.run] does,
/// guarded by the action and its chat, saying its words.
void runAction(BuildContext context, AppAction a) =>
    PressPlace.of(context)
        .run(a.run, guard: a.guard, running: a.running, label: a.title);

/// [label] as a release build's toast says a wait that has no words of its
/// own: its "…" (which asks for more) at its end, once.
String runningWords(String label) => label.endsWith('…') ? label : '$label…';
