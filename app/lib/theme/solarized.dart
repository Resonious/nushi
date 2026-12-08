import 'package:flutter/widgets.dart';

import 'package:nushi/theme/terminal_colors.dart';
import 'package:nushi/theme/tokens.dart';

// Solarized, Ethan Schoonover's palette (MIT; docs/development.md's
// Dependencies), on Nushi's tokens (ADR 0086): its base tones for the
// surfaces and text, its eight accents for status, tints and code, and
// its own sixteen terminal colors. The surfaces (ADR 0111): dark, base03
// the panes, base02 the cards and a tone under base03 the window; light,
// base2 the window, base3 the panes and a tone between them the cards.
// Where its inks read under AA on a fill Nushi's labels sit on
// (Solarized's text is base0 on base03, 4.75:1, and lower on a hovered
// row), they're taken lighter on the dark set and darker on the light
// one, keeping their hue (`tokens_test`). Code's colors are the sixteen
// as published, by Solarized's own Vim scheme's groups (green
// statements, blue identifiers, yellow types, cyan constants, orange
// preprocessor, base01 comments), and the light set's terminal is its
// sixteen; the dark set's bright green, yellow, blue and cyan are
// lighter accents where Solarized has greys, and its bright black is
// base01, since the published base03 is the background.

/// Solarized's dark set.
const solarizedDark = Tokens(
  brightness: Brightness.dark,
  window: Color(0xFF00212B),
  base: Color(0xFF002B36),
  raised: Color(0xFF073642),
  selected: Color(0xFF0E4554),
  text: Color(0xFFB4C0C0),
  textSecondary: Color(0xFFA0AEAE),
  textMuted: Color(0xFF9DAEB0),
  link: Color(0xFF5EB2F0),
  onAccent: Color(0xFFFFFFFF),
  fieldFill: Color(0xFF08404D),
  fieldBorder: Color(0xFF245A66),
  fieldBorderHover: Color(0xFF3F7380),
  grip: Color(0xFF657B83),
  accent: Color(0xFF1F6FA8),
  accentSoft: Color(0xFF0B3F5C),
  accentInk: Color(0xFF5EB2F0),
  running: Color(0xFF5EB2F0),
  needs: Color(0xFFD1A53F),
  needsSoft: Color(0xFF2F3A1C),
  done: Color(0xFFA0B43E),
  doneSoft: Color(0xFF16402A),
  idle: Color(0xFF839496),
  crashed: Color(0xFFFD8A85),
  crashedSoft: Color(0xFF3A2A33),
  shine: Color(0xFF586E75),
  shineBand: Color(0xFFEEE8D5),
  userBand: Color(0xFF0B3C58),
  userBandText: Color(0xFFEEE8D5),
  userBandMuted: Color(0xFF8BB8D8),
  userBandCode: Color(0x29CB4B16),
  userBandCodeBlock: Color(0xFF052F40),
  agentText: Color(0xFF93A1A1),
  inlineCode: Color(0x24CB4B16),
  inlineCodeText: Color(0xFFFE9A6F),
  codeBlock: Color(0xFF00252F),
  toolAccent: Color(0xFF2AA198),
  subagentTint: Color(0xFF1C2F4F),
  subagentAccent: Color(0xFFA9ADF0),
  findingsAccent: Color(0xFFC39727),
  selectionBar: Color(0xFF073642),
  selectionBarText: Color(0xFFEEE8D5),
  selectionBarBorder: Color(0x22FFFFFF),
  selectionBarDivider: Color(0x33FFFFFF),
  shadow: Color(0x33000000),
  scrim: Color(0xDD000000),
  claude: Color(0xFFD98A5F),
  ante: Color(0xFFE5A426),
  ompPlug: Color(0xFFF97316),
  pi: Color(0xFF4D9ABF),
  pig: Color(0xFFFFA8B7),
  freehand: Color(0xFFE570E1),
  monogramText: Color(0xFF002B36),
  hover: Color(0x18B4C0C0),
  pressed: Color(0x29B4C0C0),
  avatars: [
    Color(0xFF3090D7), // blue
    Color(0xFF2AA198), // teal
    Color(0xFF7E83D6), // violet
    Color(0xFFB58900), // amber
    Color(0xFFE36336), // rust
    Color(0xFFEB4F9A), // magenta
    Color(0xFF7F97A3), // slate
    Color(0xFF859900), // green
  ],
  syntax: {
    Capture.keyword: CodeInk(Color(0xFF859900)),
    Capture.declaration: CodeInk(Color(0xFF268BD2)),
    Capture.type: CodeInk(Color(0xFFB58900)),
    Capture.string: CodeInk(Color(0xFF2AA198)),
    Capture.number: CodeInk(Color(0xFFD33682)),
    Capture.regexp: CodeInk(Color(0xFFDC322F)),
    Capture.constant: CodeInk(Color(0xFF6C71C4)),
    Capture.field: CodeInk(Color(0xFF268BD2)),
    Capture.symbol: CodeInk(Color(0xFF6C71C4)),
    Capture.parameter: CodeInk(Color(0xFF93A1A1)),
    Capture.meta: CodeInk(Color(0xFFCB4B16)),
    Capture.tag: CodeInk(Color(0xFF268BD2)),
    Capture.comment: CodeInk(Color(0xFF586E75)),
    Capture.docTag: CodeInk(Color(0xFF839496), bold: true),
  },
  terminal: TerminalColors(
    black: Color(0xFF073642),
    red: Color(0xFFDC322F),
    green: Color(0xFF859900),
    yellow: Color(0xFFB58900),
    blue: Color(0xFF268BD2),
    magenta: Color(0xFFD33682),
    cyan: Color(0xFF2AA198),
    white: Color(0xFFEEE8D5),
    brightBlack: Color(0xFF586E75),
    brightRed: Color(0xFFCB4B16),
    brightGreen: Color(0xFFA3B82A),
    brightYellow: Color(0xFFD6A92A),
    brightBlue: Color(0xFF5AA9E6),
    brightMagenta: Color(0xFF6C71C4),
    brightCyan: Color(0xFF4FC2B6),
    brightWhite: Color(0xFFFDF6E3),
  ),
);

/// Solarized's light set.
const solarizedLight = Tokens(
  brightness: Brightness.light,
  window: Color(0xFFEEE8D5),
  base: Color(0xFFFDF6E3),
  raised: Color(0xFFF5EFDC),
  lifted: Color(0xFFE6DFCA),
  selected: Color(0xFFDFD8C1),
  text: Color(0xFF073642),
  textSecondary: Color(0xFF284B55),
  textMuted: Color(0xFF4F6066),
  link: Color(0xFF07619C),
  onAccent: Color(0xFFFFFFFF),
  fieldFill: Color(0xFFFDF6E3),
  fieldBorder: Color(0xFFD6CEB3),
  fieldBorderHover: Color(0xFFB4AB90),
  grip: Color(0xFF839496),
  accent: Color(0xFF1F6FA8),
  accentSoft: Color(0xFFD5DCD2),
  accentInk: Color(0xFF07619C),
  running: Color(0xFF07619C),
  needs: Color(0xFF7A5607),
  needsSoft: Color(0xFFF4E6BD),
  done: Color(0xFF556402),
  doneSoft: Color(0xFFE6EBC8),
  idle: Color(0xFF56676D),
  crashed: Color(0xFFB52121),
  crashedSoft: Color(0xFFF9DFD5),
  shine: Color(0xFF657B83),
  shineBand: Color(0xFF073642),
  userBand: Color(0xFFE3E8DC),
  userBandText: Color(0xFF073642),
  userBandMuted: Color(0xFF2F5F7F),
  userBandCode: Color(0x1FCB4B16),
  userBandCodeBlock: Color(0xFFF3EFDD),
  agentText: Color(0xFF073642),
  inlineCode: Color(0x1CCB4B16),
  inlineCodeText: Color(0xFF983303),
  codeBlock: Color(0xFFEEE8D5),
  toolAccent: Color(0xFF1D7F78),
  subagentTint: Color(0xFFEBE5E8),
  subagentAccent: Color(0xFF4D52A8),
  findingsAccent: Color(0xFF7D5A00),
  selectionBar: Color(0xFF073642),
  selectionBarText: Color(0xFFEEE8D5),
  selectionBarBorder: Color(0x22FFFFFF),
  selectionBarDivider: Color(0x33FFFFFF),
  shadow: Color(0x33000000),
  scrim: Color(0xDD000000),
  claude: Color(0xFFB0582B),
  ante: Color(0xFF93640A),
  ompPlug: Color(0xFFC2540A),
  pi: Color(0xFF2F7DA6),
  pig: Color(0xFFC24A64),
  freehand: Color(0xFFA428A1),
  monogramText: Color(0xFFFFFFFF),
  avatars: [
    Color(0xFF1F6FA8), // blue
    Color(0xFF1D7F78), // teal
    Color(0xFF5A5FB8), // violet
    Color(0xFF8A6200), // amber
    Color(0xFFB13F12), // rust
    Color(0xFFB52A6E), // magenta
    Color(0xFF56676D), // slate
    Color(0xFF5C6B00), // green
  ],
  syntax: {
    Capture.keyword: CodeInk(Color(0xFF859900)),
    Capture.declaration: CodeInk(Color(0xFF268BD2)),
    Capture.type: CodeInk(Color(0xFFB58900)),
    Capture.string: CodeInk(Color(0xFF2AA198)),
    Capture.number: CodeInk(Color(0xFFD33682)),
    Capture.regexp: CodeInk(Color(0xFFDC322F)),
    Capture.constant: CodeInk(Color(0xFF6C71C4)),
    Capture.field: CodeInk(Color(0xFF268BD2)),
    Capture.symbol: CodeInk(Color(0xFF6C71C4)),
    Capture.parameter: CodeInk(Color(0xFF586E75)),
    Capture.meta: CodeInk(Color(0xFFCB4B16)),
    Capture.tag: CodeInk(Color(0xFF268BD2)),
    Capture.comment: CodeInk(Color(0xFF93A1A1)),
    Capture.docTag: CodeInk(Color(0xFF657B83), bold: true),
  },
  terminal: TerminalColors(
    black: Color(0xFF073642),
    red: Color(0xFFDC322F),
    green: Color(0xFF859900),
    yellow: Color(0xFFB58900),
    blue: Color(0xFF268BD2),
    magenta: Color(0xFFD33682),
    cyan: Color(0xFF2AA198),
    white: Color(0xFFEEE8D5),
    brightBlack: Color(0xFF002B36),
    brightRed: Color(0xFFCB4B16),
    brightGreen: Color(0xFF586E75),
    brightYellow: Color(0xFF657B83),
    brightBlue: Color(0xFF839496),
    brightMagenta: Color(0xFF6C71C4),
    brightCyan: Color(0xFF93A1A1),
    brightWhite: Color(0xFFFDF6E3),
  ),
);
