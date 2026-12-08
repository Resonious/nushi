import 'package:markdown_view/src/fence.dart';

// Blocks a selection copied as Markdown, one from each body or run of
// other text, put together. Each is Markdown on its own; side by side,
// two could be read as one: a code fence left open takes in what
// follows, and a list right after a list of the same marker joins it.
// Nothing else is added (no labels, no rules between messages).

/// [blocks] joined with a blank line between two: a block ending in a
/// code fence still open gets its closing fence, and a list starting a
/// block right after a list of the same marker takes the other marker
/// (`*` for `-`, `)` for `.`), which starts a new list in CommonMark;
/// an HTML comment between them would show as text in Nushi. Blocks of
/// only whitespace are left out, and each block's blank lines where it
/// meets another; one block alone is returned as it is.
String joinMarkdown(List<String> blocks) {
  final parts = [
    for (final b in blocks)
      if (b.trim().isNotEmpty) b,
  ];
  if (parts.length == 1) return parts.single;
  final out = <String>[];
  for (final (i, b) in parts.indexed) {
    var block = b;
    if (i > 0) block = block.replaceFirst(_leadingBlankLines, '');
    if (i < parts.length - 1) block = _closed(block.trimRight());
    if (out.isNotEmpty) {
      if (_lastListMarker(out.last) case final marker?) {
        block = _otherMarker(block, marker);
      }
    }
    out.add(block);
  }
  return out.join('\n\n');
}

final _leadingBlankLines = RegExp(r'^(?:[ \t]*\n)+');

/// A list item's line: its marker (`-`, `*`, `+`, or a number's `.` or
/// `)`) at most one space in.
final _item = RegExp(r'^ ?(?:([-*+])|\d{1,9}([.)]))(?=[ \t]|$)');

/// [block] with its last code fence closed, if it is still open.
String _closed(String block) {
  String? open;
  for (final line in block.split('\n')) {
    if (open == null) {
      open = openingFence(line);
    } else if (closesFence(line, open)) {
      open = null;
    }
  }
  return open == null ? block : '$block\n$open';
}

/// The marker of the list [block] ends in (a bullet's character or a
/// number's `.` or `)`): its last line at most one space in starts an
/// item. Null when it ends in anything else.
String? _lastListMarker(String block) {
  final lines = block.split('\n');
  for (final line in lines.reversed) {
    if (line.trim().isEmpty || line.startsWith(RegExp(r'\s\s'))) continue;
    final m = _item.firstMatch(line);
    return m == null ? null : m[1] ?? m[2];
  }
  return null;
}

/// [block] with the items of the list it starts with, if their marker is
/// [marker], given the other one. The list ends at a line at most one
/// space in, after a blank one, that isn't an item, or at a fence there;
/// a fence's lines are never changed.
String _otherMarker(String block, String marker) {
  final lines = block.split('\n');
  final first = lines.indexWhere((l) => l.trim().isNotEmpty);
  if (first < 0) return block;
  final m = _item.firstMatch(lines[first]);
  if (m == null || (m[1] ?? m[2]) != marker) return block;
  final other = switch (marker) {
    '*' => '-',
    '.' => ')',
    ')' => '.',
    _ => '*',
  };
  String? fence;
  var blank = false;
  for (var i = first; i < lines.length; i++) {
    final line = lines[i];
    if (fence != null) {
      if (closesFence(line.trimLeft(), fence)) fence = null;
      continue;
    }
    final top = !line.startsWith(RegExp(r'\s\s'));
    final item = top ? _item.firstMatch(line) : null;
    if (line.trim().isEmpty) {
      blank = true;
      continue;
    }
    if (top && item == null && (blank || openingFence(line) != null)) break;
    blank = false;
    fence = openingFence(line.trimLeft());
    if (item == null || (item[1] ?? item[2]) != marker) continue;
    // The marker is the item's last character, before what follows it.
    final at = item.end - 1;
    lines[i] = line.replaceRange(at, at + 1, other);
  }
  return lines.join('\n');
}
