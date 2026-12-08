/// The tags of the elements Nushi's own syntaxes add to a parse, for the
/// builders that draw them and for reading a parse as they draw it
/// (`copy/slots.dart`).
library;

/// A linked file's path in plain text.
const filePathTag = 'filepath';

/// An HTML `<img>`.
const htmlImageTag = 'htmlimg';

/// A heading's mark, its first child.
const headingMarkTag = 'heading-mark';

/// The caret, where streaming text ends.
const caretTag = 'streamcaret';

/// A run of streaming text just revealed.
const freshTag = 'streamfresh';

/// [path] cut after each slash, where a line may break: "a/b" is "a/"
/// and "b". A linked file is drawn one piece a widget span.
Iterable<String> filePieces(String path) =>
    RegExp('[^/]*/|[^/]+').allMatches(path).map((m) => m[0]!);
