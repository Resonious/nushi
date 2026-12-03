/// The one kill buffer of the app (B.9.3: ⌃K fills it, ⌃Y inserts it),
/// apart from the clipboard, as AppKit keeps one. Editing arrives at S4;
/// `CodeTextStats.reset()` empties it between tests.
abstract final class KillBuffer {
  /// The last killed text; empty when nothing was killed.
  static String text = '';
}
