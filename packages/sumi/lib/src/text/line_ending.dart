/// A line's terminator as the file has it; the document's last line has
/// none (A.5).
enum LineEnding {
  /// `\n`.
  lf,

  /// `\r\n`.
  crlf,

  /// No terminator: only the document's last line.
  none,
}
