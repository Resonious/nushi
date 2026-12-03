import 'package:characters/characters.dart';

/// Grapheme cluster edges in one piece of text (a line or a chunk), by
/// `package:characters` (extended grapheme clusters, Unicode 16): the
/// shared helper every lane snaps and steps with.

/// Whether [index] is a cluster boundary of [text] (0 and `text.length`
/// are).
bool isClusterBoundary(String text, int index) {
  if (index <= 0 || index >= text.length) return true;
  return previousClusterBoundary(text, index) == index;
}

/// The last cluster boundary at or before [index].
int previousClusterBoundary(String text, int index) {
  if (index <= 0) return 0;
  if (index >= text.length) return text.length;
  final range = CharacterRange.at(text, index);
  return range.stringBeforeLength;
}

/// The first cluster boundary at or after [index].
int nextClusterBoundary(String text, int index) {
  if (index <= 0) return 0;
  if (index >= text.length) return text.length;
  final before = previousClusterBoundary(text, index);
  if (before == index) return index;
  final range = CharacterRange.at(text, before)..moveNext();
  return range.stringAfterLength == 0
      ? text.length
      : text.length - range.stringAfterLength;
}
