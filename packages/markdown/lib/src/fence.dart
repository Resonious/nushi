/// CommonMark's code fences, the one reading of them both the renderer's
/// cut (blocks.dart) and heal use, so the two agree on where a code block
/// is.
library;

import 'dart:math';

final _fence = RegExp('^ {0,3}(`{3,}|~{3,})');

/// The fence [line] opens a code block with (its run of backticks or
/// tildes), or null.
String? openingFence(String line) {
  final m = _fence.firstMatch(line);
  // A backtick fence's info string can't hold backticks.
  if (m == null || m[1]![0] == '`' && line.substring(m.end).contains('`')) {
    return null;
  }
  return m[1];
}

/// Whether [line] closes the block [fence] opened.
bool closesFence(String line, String fence) {
  final m = _fence.firstMatch(line);
  return m != null &&
      m[1]![0] == fence[0] &&
      m[1]!.length >= fence.length &&
      line.substring(m.end).trim().isEmpty;
}

/// A fence of [char] (a backtick or a tilde) safe around [text]: one longer
/// than the longest run of [char] that starts a line of it (after its
/// indent), [least] long at least. Nothing inside can close it, so the
/// text comes back from the block as written.
String fenceFor(String text, {String char = '`', int least = 3}) =>
    char * max(least, longestFenceRun(text, 0, text.length, char) + 1);

/// The longest run of [char] at a line's start, after its indent, in
/// [text] from [start] (a line's start) to [end].
int longestFenceRun(String text, int start, int end, String char) {
  final c = char.codeUnitAt(0);
  var longest = 0;
  var at = start;
  while (at < end) {
    var i = at;
    while (i < end && _isIndent(text.codeUnitAt(i))) {
      i++;
    }
    var run = 0;
    while (i + run < end && text.codeUnitAt(i + run) == c) {
      run++;
    }
    longest = max(longest, run);
    final nl = text.indexOf('\n', i + run);
    if (nl < 0 || nl >= end) break;
    at = nl + 1;
  }
  return longest;
}

bool _isIndent(int c) => c == 0x20 || c == 0x09;
