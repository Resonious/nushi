import 'package:flutter/foundation.dart';

/// The caret's blink (B.6.2): on for `caretBlink`, off as long, on a
/// `Timer`; any key, caret move or edit shows it and restarts the cycle.
/// With `CodeText.debugDeterministicCaret` it holds on and starts no
/// timer, so `pumpAndSettle` settles. The value is true in the shown half.
// Lane (c) fills the bodies; the signatures are frozen at S2. The stub
// holds the caret on.
final class CaretBlink extends ValueNotifier<bool> {
  /// A blink of [half] each way, shown.
  new({required this.half}) : super(true);

  /// Each half of the cycle.
  Duration half;

  /// Shows the caret and starts the cycle again (focus gained, a key, a
  /// caret move).
  void restart() => value = true;

  /// Stops the cycle (focus lost, dispose).
  void stop() {}
}
