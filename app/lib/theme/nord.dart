import 'package:flutter/widgets.dart';

import 'package:nushi/theme/terminal_colors.dart';
import 'package:nushi/theme/tokens.dart';

// Nord, Arctic Ice Studio's palette (MIT; docs/development.md's
// Dependencies), on Nushi's tokens (ADR 0086): Polar Night's surfaces,
// Snow Storm's text, Frost for the accent and links, Aurora for status,
// and nord-iterm2's terminal colors. Nord has a dark form only: the
// light set is Snow Storm's surfaces with Polar Night's text, Frost and
// Aurora taken darker to read there. Inks too light or dark for AA on a
// fill Nushi's labels sit on are moved in lightness, keeping their hue;
// the dark set's code is Nord's own (nord9 keywords, nord8 functions,
// nord7 types, nord14 strings, nord15 numbers, nord12 annotations), its
// comments the #616E88 Nord's editor themes use. The
// surfaces (ADR 0111): dark, nord0 the panes, nord1 the cards, nord2 and
// nord3 what's raised on them, and a tone under nord0 the window; light,
// nord4 the window, nord6 the panes and nord5 the cards.

/// Nord's dark set.
const nordDark = Tokens(
  brightness: Brightness.dark,
  window: Color(0xFF242933),
  base: Color(0xFF2E3440),
  raised: Color(0xFF3B4252),
  lifted: Color(0xFF434C5E),
  segment: Color(0xFF4C566A),
  selected: Color(0xFF464F61),
  text: Color(0xFFECEFF4),
  textSecondary: Color(0xFFD8DEE9),
  textMuted: Color(0xFFBAC2D1),
  link: Color(0xFF92CADA),
  onAccent: Color(0xFFFFFFFF),
  fieldFill: Color(0xFF404859),
  fieldBorder: Color(0xFF555F74),
  fieldBorderHover: Color(0xFF6A758B),
  grip: Color(0xFF7B869A),
  accent: Color(0xFF4F6F97),
  accentSoft: Color(0xFF3D4F6A),
  accentInk: Color(0xFF92CADA),
  running: Color(0xFF92CADA),
  needs: Color(0xFFEBCB8B),
  needsSoft: Color(0xFF4A4637),
  done: Color(0xFFAFCA98),
  doneSoft: Color(0xFF3C4A40),
  idle: Color(0xFFB4BCCB),
  crashed: Color(0xFFFEACB3),
  crashedSoft: Color(0xFF4D3A43),
  shine: Color(0xFF9AA3B5),
  shineBand: Color(0xFFECEFF4),
  userBand: Color(0xFF38495F),
  userBandText: Color(0xFFECEFF4),
  userBandMuted: Color(0xFFB6CDE2),
  userBandCode: Color(0x2ED08770),
  userBandCodeBlock: Color(0xFF2F3A4B),
  agentText: Color(0xFFECEFF4),
  inlineCode: Color(0x29D08770),
  inlineCodeText: Color(0xFFFEC7B0),
  codeBlock: Color(0xFF282D38),
  toolAccent: Color(0xFF8FBCBB),
  subagentTint: Color(0xFF3F3C51),
  subagentAccent: Color(0xFFD3BCCD),
  findingsAccent: Color(0xFFEBCB8B),
  selectionBar: Color(0xFF3B4252),
  selectionBarText: Color(0xFFECEFF4),
  selectionBarBorder: Color(0x22FFFFFF),
  selectionBarDivider: Color(0x33FFFFFF),
  shadow: Color(0x33000000),
  scrim: Color(0xDD000000),
  claude: Color(0xFFDA8B60),
  ante: Color(0xFFE5A426),
  ompPlug: Color(0xFFFD771F),
  pi: Color(0xFF5AA7CC),
  pig: Color(0xFFFFA8B7),
  freehand: Color(0xFFE570E1),
  monogramText: Color(0xFF2E3440),
  avatars: [
    Color(0xFF81A1C1), // blue
    Color(0xFF8FBCBB), // teal
    Color(0xFFB892B1), // violet
    Color(0xFFEBCB8B), // amber
    Color(0xFFD58C75), // rust
    Color(0xFFC895B8), // magenta
    Color(0xFF9AA8BB), // slate
    Color(0xFFA3BE8C), // green
  ],
  syntax: {
    Capture.keyword: CodeInk(Color(0xFF81A1C1)),
    Capture.declaration: CodeInk(Color(0xFF88C0D0)),
    Capture.type: CodeInk(Color(0xFF8FBCBB)),
    Capture.string: CodeInk(Color(0xFFA3BE8C)),
    Capture.number: CodeInk(Color(0xFFB48EAD)),
    Capture.regexp: CodeInk(Color(0xFFEBCB8B)),
    Capture.constant: CodeInk(Color(0xFFB48EAD)),
    Capture.field: CodeInk(Color(0xFFD8DEE9)),
    Capture.symbol: CodeInk(Color(0xFFB48EAD)),
    Capture.parameter: CodeInk(Color(0xFFD8DEE9)),
    Capture.meta: CodeInk(Color(0xFFD08770)),
    Capture.tag: CodeInk(Color(0xFF81A1C1)),
    Capture.comment: CodeInk(Color(0xFF616E88)),
    Capture.docTag: CodeInk(Color(0xFF8FBCBB), bold: true),
  },
  terminal: TerminalColors(
    black: Color(0xFF3B4252),
    red: Color(0xFFBF616A),
    green: Color(0xFFA3BE8C),
    yellow: Color(0xFFEBCB8B),
    blue: Color(0xFF81A1C1),
    magenta: Color(0xFFB48EAD),
    cyan: Color(0xFF88C0D0),
    white: Color(0xFFE5E9F0),
    brightBlack: Color(0xFF4C566A),
    brightRed: Color(0xFFBF616A),
    brightGreen: Color(0xFFA3BE8C),
    brightYellow: Color(0xFFEBCB8B),
    brightBlue: Color(0xFF81A1C1),
    brightMagenta: Color(0xFFB48EAD),
    brightCyan: Color(0xFF8FBCBB),
    brightWhite: Color(0xFFECEFF4),
  ),
);

/// Nord's light set.
const nordLight = Tokens(
  brightness: Brightness.light,
  window: Color(0xFFD8DEE9),
  base: Color(0xFFECEFF4),
  raised: Color(0xFFE5E9F0),
  selected: Color(0xFFD3D9E4),
  text: Color(0xFF2E3440),
  textSecondary: Color(0xFF3B4252),
  textMuted: Color(0xFF4C566A),
  link: Color(0xFF375D8B),
  onAccent: Color(0xFFFFFFFF),
  fieldFill: Color(0xFFECEFF4),
  fieldBorder: Color(0xFFC6CEDB),
  fieldBorderHover: Color(0xFFA4AEC0),
  grip: Color(0xFF7B869A),
  accent: Color(0xFF5578A3),
  accentSoft: Color(0xFFBCDCFF),
  accentInk: Color(0xFF375D8B),
  running: Color(0xFF375D8B),
  needs: Color(0xFF7A5806),
  needsSoft: Color(0xFFF2E6C8),
  done: Color(0xFF476730),
  doneSoft: Color(0xFFDCE7D5),
  idle: Color(0xFF4C566A),
  crashed: Color(0xFF9E3E48),
  crashedSoft: Color(0xFFF2DADC),
  shine: Color(0xFF6B7589),
  shineBand: Color(0xFF2E3440),
  userBand: Color(0xFFD6E0ED),
  userBandText: Color(0xFF2E3440),
  userBandMuted: Color(0xFF3F5B80),
  userBandCode: Color(0x1FA65A3E),
  userBandCodeBlock: Color(0xFFE9EEF5),
  agentText: Color(0xFF2E3440),
  inlineCode: Color(0x1CA65A3E),
  inlineCodeText: Color(0xFF883D23),
  codeBlock: Color(0xFFDEE3EC),
  toolAccent: Color(0xFF3C7A78),
  subagentTint: Color(0xFFE4DCE6),
  subagentAccent: Color(0xFF6E4B67),
  findingsAccent: Color(0xFF77560A),
  selectionBar: Color(0xFF3B4252),
  selectionBarText: Color(0xFFECEFF4),
  selectionBarBorder: Color(0x22FFFFFF),
  selectionBarDivider: Color(0x33FFFFFF),
  shadow: Color(0x33000000),
  scrim: Color(0xDD000000),
  claude: Color(0xFFB0582B),
  ante: Color(0xFF93640A),
  ompPlug: Color(0xFFB95008),
  pi: Color(0xFF2B769E),
  pig: Color(0xFFC24A64),
  freehand: Color(0xFFA428A1),
  monogramText: Color(0xFFFFFFFF),
  avatars: [
    Color(0xFF4C6F99), // blue
    Color(0xFF3C7A78), // teal
    Color(0xFF7D5B78), // violet
    Color(0xFF7D5B0C), // amber
    Color(0xFFA45A3F), // rust
    Color(0xFF9A4F79), // magenta
    Color(0xFF5D6A80), // slate
    Color(0xFF4B6B34), // green
  ],
  syntax: {
    Capture.keyword: CodeInk(Color(0xFF476A94)),
    Capture.declaration: CodeInk(Color(0xFF2F6F86)),
    Capture.type: CodeInk(Color(0xFF347270)),
    Capture.string: CodeInk(Color(0xFF4B6B34)),
    Capture.number: CodeInk(Color(0xFF7D5B78)),
    Capture.regexp: CodeInk(Color(0xFF7D5B0C)),
    Capture.constant: CodeInk(Color(0xFF7D5B78)),
    Capture.field: CodeInk(Color(0xFF3B4252)),
    Capture.symbol: CodeInk(Color(0xFF7D5B78)),
    Capture.parameter: CodeInk(Color(0xFF3B4252)),
    Capture.meta: CodeInk(Color(0xFF9E5439)),
    Capture.tag: CodeInk(Color(0xFF476A94)),
    Capture.comment: CodeInk(Color(0xFF7A8599)),
    Capture.docTag: CodeInk(Color(0xFF3C7A78), bold: true),
  },
  terminal: TerminalColors(
    black: Color(0xFF3B4252),
    red: Color(0xFFA3434D),
    green: Color(0xFF4B6B34),
    yellow: Color(0xFF7D5B0C),
    blue: Color(0xFF4C6F99),
    magenta: Color(0xFF7D5B78),
    cyan: Color(0xFF2F6F86),
    white: Color(0xFFD8DEE9),
    brightBlack: Color(0xFF4C566A),
    brightRed: Color(0xFFBF616A),
    brightGreen: Color(0xFF5E7F45),
    brightYellow: Color(0xFF946F17),
    brightBlue: Color(0xFF5E81AC),
    brightMagenta: Color(0xFF93708D),
    brightCyan: Color(0xFF3C7A78),
    brightWhite: Color(0xFFE5E9F0),
  ),
);
