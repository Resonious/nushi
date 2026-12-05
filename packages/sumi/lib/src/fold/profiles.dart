import 'package:meta/meta.dart';

/// Per-language lexing data for the fold scanner and the comment command
/// (A.8.2). A profile is data; [forLanguage] picks one by the app's
/// language id.
@immutable
final class LanguageProfile {
  /// A profile; every field has a default, which together make [generic].
  const new({
    this.lineComment,
    this.blockComment,
    this.quotes = '',
    this.multiLineStrings = const [],
    this.openers = '{[(',
    this.offSide = false,
    this.yamlSequences = false,
    this.hashComment = false,
    this.markdown = false,
  });

  /// The profile of the app's language id [id] (highlight.js keys, after
  /// the app's aliases, NU/app/lib/editor/syntax_languages.dart:6-11):
  /// the table of A.8.2; [generic] for anything not listed or null.
  static LanguageProfile forLanguage(String? id) => switch (id) {
    'go' => _go,
    'dart' => _dart,
    'javascript' || 'typescript' => _javascript,
    'rust' => _rust,
    'c' || 'cpp' || 'objectivec' || 'csharp' || 'groovy' || 'php' => _cLike,
    'java' || 'swift' => _javaLike,
    'kotlin' || 'scala' => _kotlinLike,
    'css' => _css,
    'scss' || 'less' => _scss,
    'json' => _json,
    'python' => _python,
    'yaml' => _yaml,
    'ruby' => _ruby,
    'bash' || 'sh' || 'zsh' || 'fish' => _bash,
    'sql' => _sql,
    'xml' || 'html' => _xml,
    'markdown' => _markdown,
    _ => generic,
  };

  /// Any other id, or null: indent and brackets only.
  static const LanguageProfile generic = LanguageProfile();

  /// The line comment token: '//', '#', '--'; null when none.
  final String? lineComment;

  /// The block comment pair and whether it nests; null when none.
  final ({String open, String close, bool nests})? blockComment;

  /// One-line string quotes, one character each.
  final String quotes;

  /// Strings that span lines; they fold as `block`.
  final List<({String open, String close, bool raw})> multiLineStrings;

  /// Brackets that fold.
  final String openers;

  /// Blank lines go to the block below.
  final bool offSide;

  /// `- ` counts one deeper.
  final bool yamlSequences;

  /// `#` starts a comment only at a word start.
  final bool hashComment;

  /// Headings, fences, lists.
  final bool markdown;
}

const ({String open, String close, bool nests}) _cBlock = (
  open: '/*',
  close: '*/',
  nests: false,
);
const ({String open, String close, bool nests}) _cNests = (
  open: '/*',
  close: '*/',
  nests: true,
);
const ({String open, String close, bool nests}) _htmlBlock = (
  open: '<!--',
  close: '-->',
  nests: false,
);

const _go = LanguageProfile(
  lineComment: '//',
  blockComment: _cBlock,
  quotes: '"\'',
  multiLineStrings: [(open: '`', close: '`', raw: true)],
);

const _dart = LanguageProfile(
  lineComment: '//',
  blockComment: _cNests,
  quotes: '"\'',
  multiLineStrings: [
    (open: "r'''", close: "'''", raw: true),
    (open: 'r"""', close: '"""', raw: true),
    (open: "'''", close: "'''", raw: false),
    (open: '"""', close: '"""', raw: false),
  ],
);

const _javascript = LanguageProfile(
  lineComment: '//',
  blockComment: _cBlock,
  quotes: '"\'',
  multiLineStrings: [(open: '`', close: '`', raw: false)],
);

// A `'` outside [quotes] is a char literal only as 'x' or '\…' (the
// scanner's rule), so a lifetime `'a` opens nothing.
const _rust = LanguageProfile(
  lineComment: '//',
  blockComment: _cNests,
  quotes: '"',
  multiLineStrings: [
    (open: 'r##"', close: '"##', raw: true),
    (open: 'r#"', close: '"#', raw: true),
    (open: 'r"', close: '"', raw: true),
  ],
);

const _cLike = LanguageProfile(
  lineComment: '//',
  blockComment: _cBlock,
  quotes: '"\'',
);

const _javaLike = LanguageProfile(
  lineComment: '//',
  blockComment: _cBlock,
  quotes: '"\'',
  multiLineStrings: [(open: '"""', close: '"""', raw: false)],
);

const _kotlinLike = LanguageProfile(
  lineComment: '//',
  blockComment: _cBlock,
  quotes: '"\'',
  multiLineStrings: [(open: '"""', close: '"""', raw: true)],
);

const _css = LanguageProfile(blockComment: _cBlock, quotes: '"\'');

const _scss = LanguageProfile(
  lineComment: '//',
  blockComment: _cBlock,
  quotes: '"\'',
);

const _json = LanguageProfile(
  lineComment: '//',
  blockComment: _cBlock,
  quotes: '"',
  openers: '{[',
);

const _python = LanguageProfile(
  lineComment: '#',
  quotes: '"\'',
  multiLineStrings: [
    (open: '"""', close: '"""', raw: false),
    (open: "'''", close: "'''", raw: false),
  ],
  offSide: true,
);

const _yaml = LanguageProfile(
  lineComment: '#',
  quotes: '"\'',
  openers: '{[',
  offSide: true,
  yamlSequences: true,
  hashComment: true,
);

// `=begin` and `=end` count only at column 0 (a block comment token that
// starts with `=`).
const _ruby = LanguageProfile(
  lineComment: '#',
  blockComment: (open: '=begin', close: '=end', nests: false),
  quotes: '"\'',
);

const _bash = LanguageProfile(
  lineComment: '#',
  quotes: '"\'',
  hashComment: true,
);

const _sql = LanguageProfile(
  lineComment: '--',
  blockComment: _cBlock,
  quotes: '\'"',
  openers: '(',
);

const _xml = LanguageProfile(blockComment: _htmlBlock, openers: '');

const _markdown = LanguageProfile(
  blockComment: _htmlBlock,
  openers: '',
  offSide: true,
  markdown: true,
);
