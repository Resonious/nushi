// The blink reads the test switch that holds it still (B.6.2).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sumi/src/widget/code_text.dart';

/// The caret's blink (B.6.2): on for `caretBlink`, off as long, on a
/// `Timer`; any key, caret move or edit shows it and restarts the cycle.
/// With `CodeText.debugDeterministicCaret` it holds on and starts no
/// timer, so `pumpAndSettle` settles. The value is true in the shown half.
final class CaretBlink extends ValueNotifier<bool> {
  /// A blink of [half] each way, shown.
  new({required this.half}) : super(true);

  /// Each half of the cycle; a change applies from the next restart.
  Duration half;

  Timer? _timer;

  /// Shows the caret and starts the cycle again (focus gained, a key, a
  /// caret move).
  void restart() {
    _timer?.cancel();
    _timer = null;
    value = true;
    if (CodeText.debugDeterministicCaret || half <= Duration.zero) return;
    _timer = Timer.periodic(half, (_) => value = !value);
  }

  /// Stops the cycle (focus lost, dispose); the caret is left in its shown
  /// half, so focus coming back shows it at once.
  void stop() {
    _timer?.cancel();
    _timer = null;
    value = true;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
