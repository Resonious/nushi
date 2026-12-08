/// Text written back into Markdown, escaped so it shows as it did.
///
/// Some escapes are always made: a line's start that would open a block
/// (a heading, a quote, a list item, a fence, a rule or a heading's
/// underline) gets `\` before its marker, `<` before what could start a
/// tag becomes `\<`, and `&` before what could be an entity `&amp;`. Nushi
/// shows HTML as text, so a parse of its own can't tell these were needed,
/// but GitHub or an agent would read them as HTML. Beyond those, a level
/// says how much else is escaped: 1 nothing, 2 `*`, `_` and `~` too, 3
/// also `` ` ``, `[`, `]` and `\`. A writer tries the levels in order and
/// keeps the first whose parse shows the text again.
library;

/// The most escaping [escapeText] does.
const maxEscapeLevel = 3;

/// [text] escaped at [level]; its first line starts a line when
/// [lineStart], as every line after a newline in it does.
String escapeText(String text, int level, {required bool lineStart}) {
  final before = <int>{};
  final lines = text.split('\n');
  var at = 0;
  for (final (i, line) in lines.indexed) {
    if (i > 0 || lineStart) {
      if (_blockStart(line) case final marker?) before.add(at + marker);
    }
    at += line.length + 1;
  }
  final out = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    final escaped =
        before.contains(i) ||
        level >= 2 && '*_~'.contains(c) ||
        level >= 3 && r'`[]\'.contains(c) ||
        c == '<' && _tagStart.hasMatch(text.substring(i + 1, _cap(text, i)));
    if (c == '&' && _entity.matchAsPrefix(text, i + 1) != null) {
      out.write('&amp;');
      continue;
    }
    if (escaped) out.write(r'\');
    out.write(c);
  }
  return out.toString();
}

int _cap(String text, int i) => i + 2 > text.length ? text.length : i + 2;

final _tagStart = RegExp('^[A-Za-z/!?]');

final _entity = RegExp('#?[A-Za-z0-9]+;');

/// Where in [line] a backslash keeps it from opening a block: before the
/// marker, after its indent (a number's `.` or `)`); null for prose.
int? _blockStart(String line) {
  if (_numbered.firstMatch(line) case final m?) return m.end;
  for (final r in _openers) {
    if (r.firstMatch(line) case final m?) return m[1]!.length;
  }
  return null;
}

// A numbered item's number: the backslash goes before its `.` or `)`.
final _numbered = RegExp(r'^ {0,3}\d{1,9}(?=[.)](?:[ \t]|$))');

final _openers = [
  // A heading, a quote, a bullet or a heading's `=` underline.
  RegExp(r'^( {0,3})(?:#{1,6}|[>+\-*=])(?:[ \t]|$)'),
  // A fence.
  RegExp('^( {0,3})(?:```|~~~)'),
  // A rule or a heading's underline: only `-`, `*`, `_` or `=` and spaces.
  RegExp(r'^( {0,3})[-*_=][-*_= \t]*$'),
];
