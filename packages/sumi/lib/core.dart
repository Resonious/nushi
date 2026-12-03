/// The pure-Dart core of sumi: the document, its changes and history,
/// folds, rows, words and the background worker, with no Flutter import,
/// so it compiles for the web (A.1.1). Everything it offers is named in
/// the `show` lists below, and nothing else is exported.
library;

export 'src/unicode/fnv.dart' show fnv1a32;
