// The marks' path data runs on over adjacent strings, and SVG path
// commands need no space between them.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'package:flutter/foundation.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';
import 'package:path_parsing/path_parsing.dart';

/// An agent's mark, [size] square: the agent's own icon where Nushi
/// bundles one, in the agent's own color ([agentColor]; oh-my-pi's plug in
/// its orange), and what has no color of its own (Codex's Blossom,
/// oh-my-pi's π, OpenCode's O) in [ink], the secondary text's if not
/// given; else its initial on a rounded square of [ink]. [color], when
/// given, draws it all in that one color instead (an archived chat's,
/// muted). One mark per agent wherever a chat's agent shows.
class AgentMark extends StatelessWidget {
  const new(this.agent, {super.key, this.size = 14, this.ink, this.color});

  final String agent; // as Agent.name, such as "claude"
  final double size;
  final Color? ink;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final ink = color ?? this.ink ?? t.textSecondary;
    if (_marks[agent] case (final path, final box)) {
      final layers = switch ((agent, color)) {
        ('opencode', _) => [
          (path, ink),
          (_opencodeBlock, ink.withValues(alpha: _opencodeBlockAlpha)),
        ],
        (_, final one?) => [(path, one)],
        ('omp', _) => [(_ompParts.$1, ink), (_ompParts.$2, t.ompPlug)],
        _ => [(path, agentColor(agent, t) ?? ink)],
      };
      return CustomPaint(size: Size.square(size), painter: _Mark(layers, box));
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(size / 5),
      ),
      child: Text(
        agentTitle(agent)[0],
        style: theme
            .ui(t.monogramText, size: size * 0.64, weight: FontWeight.w600)
            .copyWith(height: 1),
      ),
    );
  }
}

/// The color an agent's mark is drawn in, from its own logo, if it has
/// one: Claude's is Anthropic's; Codex's Blossom is black or white in
/// OpenAI's use, and OpenCode's O in its own, so the text's color;
/// oh-my-pi's is its plug's alone.
Color? agentColor(String agent, Tokens t) => switch (agent) {
  'claude' => t.claude,
  'ante' => t.ante,
  'pi' => t.pi,
  'pig' => t.pig,
  'freehand' => t.freehand,
  _ => null,
};

/// [layers], each a path in a color, their [box] fitted and centred in
/// the square.
class _Mark extends CustomPainter {
  new(this.layers, this.box);

  final List<(Path, Color)> layers;
  final Rect box;

  @override
  void paint(Canvas canvas, Size size) {
    final side = box.longestSide;
    canvas
      ..scale(size.width / side)
      ..translate(
        (side - box.width) / 2 - box.left,
        (side - box.height) / 2 - box.top,
      );
    for (final (path, color) in layers) {
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_Mark old) =>
      old.box != box || !listEquals(old.layers, layers);
}

/// SVG path data (a path's `d`) as a [Path], read by path_parsing, the
/// parser flutter_svg brings.
Path _svgPath(String d) {
  final writer = _PathWriter();
  writeSvgPathDataToPath(d, writer);
  return writer.path;
}

/// Writes path_parsing's segments (arcs and quadratics as cubics) into a
/// [Path].
class _PathWriter implements PathProxy {
  final path = Path();

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void close() => path.close();
}

/// The agents' own icons, each with the box it's drawn in: Claude's and
/// Codex's from the ACP registry (`cdn.agentclientprotocol.com`, as
/// `claude-acp.svg` and `codex-acp.svg`), Ante's from its docs' logo
/// (`ante.png` in AntigmaLabs/ante), oh-my-pi's from its repository
/// (`assets/icon.svg`), Pi's from pi.dev's `logo.svg`, PiG's from its pig
/// sprite, OpenCode's from its repository (`packages/identity/mark.svg`
/// in anomalyco/opencode), Freehand's script f from its repository
/// (`src/freehand/web/logo-on-dark.svg` in microsoft/FreeHand), all in
/// one color.
/// docs/user/agent-marks.md has their terms.
final Map<String, (Path, Rect)> _marks = {
  'claude': (_svgPath(_claude), const Rect.fromLTWH(0, 0, 1200, 1200)),
  'codex': (_svgPath(_codex), const Rect.fromLTWH(0, 0, 24, 24)),
  'ante': (_ante(), const Rect.fromLTRB(14, 32, 248, 235)),
  'omp': (_omp(), const Rect.fromLTRB(10, 8, 110, 82)),
  'pi': (_svgPath(_pi), const Rect.fromLTRB(165, 165, 635, 635)),
  'pig': (_pig(), const Rect.fromLTRB(1, 0, 15, 12)),
  'opencode': (_svgPath(_opencode), const Rect.fromLTRB(128, 96, 384, 416)),
  'freehand': (
    _svgPath(_freehand),
    const Rect.fromLTRB(-3.4, -9.5, 183.3, 251.3),
  ),
};

/// Ante's pixel ghost, its pixels as runs of the 262×266 PNG.
Path _ante() {
  const rows = [
    (32, 49, [(116, 143)]),
    (45, 57, [(60, 74), (187, 200)]),
    (49, 66, [(102, 157)]),
    (66, 83, [(60, 74), (88, 171), (187, 199)]),
    (83, 117, [(46, 213)]),
    (100, 117, [(14, 32), (229, 248)]),
    (117, 133, [(14, 248)]),
    (133, 167, [(32, 81), (102, 158), (180, 227)]),
    (167, 201, [(46, 213)]),
    (201, 218, [(60, 199)]),
    (218, 235, [(74, 102), (159, 185)]),
  ];
  final path = Path();
  for (final (top, bottom, runs) in rows) {
    for (final (left, right) in runs) {
      path.addRect(
        Rect.fromLTRB(
          left.toDouble(),
          top.toDouble(),
          right.toDouble(),
          bottom.toDouble(),
        ),
      );
    }
  }
  return path;
}

/// oh-my-pi's π with a plug on its right leg (the plug's two pins cut
/// out; the bar's two dots, in the bar's place in one color, left out),
/// in one color.
Path _omp() => Path.combine(PathOperation.union, _ompParts.$1, _ompParts.$2);

/// oh-my-pi's mark in its two colors' parts: the π (white in its logo)
/// without the plug, and the plug (orange) without its pins.
final (Path, Path) _ompParts = () {
  RRect r(double x, double y, double w, double h, double radius) =>
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(radius),
      );
  final pi = Path()
    ..addRRect(r(10, 8, 100, 12, 2))
    ..addRRect(r(25, 20, 12, 62, 2))
    ..addRRect(r(75, 20, 12, 45, 2));
  final plug = Path()..addRRect(r(71, 55, 20, 16, 3));
  final pins = Path()
    ..addRRect(r(76, 59, 3, 8, 1))
    ..addRRect(r(82, 59, 3, 8, 1));
  return (
    Path.combine(PathOperation.difference, pi, plug),
    Path.combine(PathOperation.difference, plug, pins),
  );
}();

/// PiG's pig head: the 16×14 sprite its terminal draws (`pigMascot` in
/// `coding/piglogin/art.go` of MichaelKinsy/PiG, MIT), its empty first and
/// last rows left out, in one color: the eyes and the snout cut out, the
/// nostrils kept.
Path _pig() {
  const rows = [
    '...####..####...',
    '...####..####...',
    '..############..',
    '.##############.',
    '.###..####..###.',
    '.###..####..###.',
    '.#####....#####.',
    '.####.#..#.####.',
    '.#####....#####.',
    '.##############.',
    '..############..',
    '...##########...',
  ];
  final path = Path();
  for (final (y, row) in rows.indexed) {
    for (final run in RegExp('#+').allMatches(row)) {
      path.addRect(
        Rect.fromLTRB(
          run.start.toDouble(),
          y.toDouble(),
          run.end.toDouble(),
          y + 1.0,
        ),
      );
    }
  }
  return path;
}

/// OpenCode's O: the frame of its mark, without the square it sits on.
/// The mark fills it by the even-odd rule; its hole runs against the
/// frame, so the default rule leaves it open too.
const _opencode = 'M384 416H128V96H384V416ZM320 160H192V352H320V160Z';

/// The block in the lower two thirds of OpenCode's O, a dim gray in its
/// mark: here the frame's color, faint, as in its one-color logos
/// (`opencode-logo-transparent-*.svg`: 0.2 on light, 0.28 on dark; the
/// dark one's here in both themes, so it shows at a mark's size).
final Path _opencodeBlock = _svgPath('M320 224V352H192V224H320Z');
const _opencodeBlockAlpha = 0.28;

/// Pi's three pieces, in one color here.
const _pi =
    'M165.29 165.29H517.36V400H400V282.65H165.29Z'
    'M165.29 282.65H282.65V400H400V517.36H282.65V634.72H165.29Z'
    'M517.36 400H634.72V634.72H517.36Z';

/// Freehand's script f, from `src/freehand/web/logo-on-dark.svg` in
/// microsoft/FreeHand (MIT), in one color here.
const _freehand =
    'M10.1 167.37Q6.14 168.52 2.52 166.53Q-1.11 164.53 -2.25 160.57'
    'Q-3.4 156.6 -1.41 152.98Q0.58 149.36 4.55 148.21'
    'Q27.17 141.6 51.02 123.24Q51.86 108.67 52.62 91.19'
    'Q52.71 89.07 52.76 88Q52.8 87 52.89 84.98Q53.8 64.24 54.43 53.86'
    'Q54.49 52.81 54.61 50.67Q55.63 32.59 58.04 24'
    'Q62.71 7.45 74.16 -1.48Q84.48 -9.52 97.4 -9.08'
    'Q110.56 -8.63 119.97 0.43Q127.37 7.55 130.91 19'
    'Q138.19 42.51 123.19 71.27Q110.88 94.89 88.05 117.33'
    'Q87.46 128.81 86.94 136.69Q86.62 141.51 86.27 146.1'
    'Q93.83 143.09 102.1 140.37Q133.49 130.04 171.48 124.77'
    'Q175.58 124.21 178.87 126.7Q182.16 129.2 182.73 133.29'
    'Q183.29 137.39 180.8 140.68Q178.3 143.97 174.21 144.54'
    'Q144.04 148.72 118.23 156.28Q99.44 161.79 84.2 168.71'
    'Q82.51 184.18 80.33 196.03Q76.99 214.26 73.02 224.02'
    'Q68.2 235.91 59.6 242.9Q49.24 251.32 36.79 250.6'
    'Q27.75 250.07 21.33 244.74Q11.56 236.63 12.05 221.59'
    'Q12.44 209.95 18.46 198.04Q25.15 184.78 38.94 173.15'
    'Q43.08 169.65 47.76 166.36Q48.57 158.57 49.33 148.76'
    'Q29.33 161.75 10.1 167.37Z'
    'M89.5 86.3Q107.69 64.26 112.34 44.43Q113.85 37.96 113.41 32.6'
    'Q112.9 26.41 110.34 20.92Q108.94 17.93 107.1 15.92'
    'Q102.83 11.23 99.52 14.06Q95.52 17.49 92.97 29.67'
    'Q91.97 34.45 91.46 44.39Q91.42 45.25 91.39 45.68'
    'L91 53.41L90.56 62.36Q90.21 69.82 89.57 84.76Q89.54 85.53 89.5 86.3Z'
    'M43.57 196.34Q37.07 203.82 34.19 211.89Q32.41 216.87 32.06 220.98'
    'Q31.51 227.48 33.3 228.44Q33.49 228.32 33.79 228.02'
    'Q34.99 226.8 36.35 223.94Q38.2 220.02 39.73 214.44'
    'Q41.5 207.98 43.57 196.34Z';

const _claude =
    'M234 800.2L468.6 668.5L472.6 657.1L468.6 650.7L457.2 650.7L418 648.3'
    'L283.9 644.7L167.6 639.9L54.9 633.8L26.6 627.8L0 592.8L2.7 575.3'
    'L26.6 559.2L60.7 562.2L136.2 567.4L249.4 575.2L331.6 580L453.3 592.7'
    'L472.6 592.7L475.3 584.9L468.7 580L463.6 575.2L346.4 495.8L219.5 411.9'
    'L153.1 363.5L117.2 339.1L99.1 316.1L91.2 266L123.9 230.1L167.7 233.1'
    'L178.9 236.1L223.2 270.2L318 343.6L441.8 434.7L459.9 449.8L467.2 444.6'
    'L468.1 441L459.9 427.4L392.6 305.7L320.8 181.9L288.8 130.6L280.3 99.9'
    'C277.4 87.2 275.2 76.6 275.2 63.6L312.3 13.2L332.9 6.6L382.4 13.2'
    'L403.2 31.3L434 101.7L483.9 212.5L561.2 363.2L583.8 407.9L595.9 449.3'
    'L600.4 462L608.2 462L608.2 454.7L614.6 369.8L626.3 265.6L637.8 131.5'
    'L641.7 93.7L660.4 48.5L697.5 24L726.5 37.9L750.4 72L747.1 94.1'
    'L732.9 186.2L705.1 330.5L687 427.2L697.5 427.2L709.6 415.1L758.5 350.2'
    'L840.6 247.5L876.9 206.7L919.2 161.7L946.3 140.3L997.6 140.3'
    'L1035.4 196.4L1018.5 254.4L965.6 321.4L921.8 378.2L859 462.8'
    'L819.8 530.4L823.4 535.8L832.8 534.9L974.7 504.7L1051.3 490.9'
    'L1142.8 475.2L1184.2 494.5L1188.7 514.1L1172.5 554.3L1074.6 578.5'
    'L959.8 601.4L788.9 641.9L786.8 643.4L789.3 646.4L866.3 653.6'
    'L899.2 655.4L979.8 655.4L1129.9 666.6L1169.2 692.5L1192.7 724.3'
    'L1188.7 748.4L1128.3 779.2L1046.8 759.9L856.6 714.6L791.4 698.3'
    'L782.3 698.3L782.3 703.7L836.7 756.9L936.3 846.8L1061.1 962.8'
    'L1067.4 991.5L1051.4 1014.1L1034.5 1011.7L924.9 929.2L882.6 892.1'
    'L786.8 811.5L780.5 811.5L780.5 819.9L802.6 852.2L919.1 1027.4'
    'L925.1 1081.1L916.7 1098.6L886.5 1109.2L853.3 1103.1L785.1 1007.4'
    'L714.7 899.5L657.9 802.9L651 806.8L617.5 1167.7L601.8 1186.1'
    'L565.5 1200L535.3 1177L519.3 1139.9L535.3 1066.6L554.7 970.8'
    'L570.4 894.7L584.5 800.1L593 768.7L592.4 766.6L585.5 767.5L514.2 865.4'
    'L405.8 1011.9L320.1 1103.7L299.5 1111.8L263.9 1093.4L267.2 1060.4'
    'L287.1 1031.1L405.8 880.1L477.4 786.5L523.7 732.5L523.3 724.7'
    'L520.6 724.7L205.3 929.4L149.2 936.6L125 914L128 876.9L139.4 864.8'
    'L234.2 799.6L233.9 799.9Z';

const _codex =
    'M22.282 9.821a5.985 5.985 0 0 0-.516-4.91 6.046 6.046 0 0 '
    '0-6.51-2.9A6.065 6.065 0 0 0 4.981 4.18a5.985 5.985 0 0 0-3.998 2.9 '
    '6.046 6.046 0 0 0 .743 7.097 5.98 5.98 0 0 0 .51 4.911 6.051 6.051 0 0 '
    '0 6.515 2.9A5.985 5.985 0 0 0 13.26 24a6.056 6.056 0 0 0 5.772-4.206 '
    '5.99 5.99 0 0 0 3.997-2.9 6.056 6.056 0 0 0-.747-7.073zM13.26 '
    '22.43a4.476 4.476 0 0 1-2.876-1.04l.141-.081 4.779-2.758a.795.795 0 0 '
    '0 .392-.681v-6.737l2.02 1.168a.071.071 0 0 1 .038.052v5.583a4.504 '
    '4.504 0 0 1-4.494 4.494zM3.6 18.304a4.47 4.47 0 0 '
    '1-.535-3.014l.142.085 4.783 2.759a.771.771 0 0 0 .78 '
    '0l5.843-3.369v2.332a.08.08 0 0 1-.033.062L9.74 19.95a4.5 4.5 0 0 '
    '1-6.14-1.646zM2.34 7.896a4.485 4.485 0 0 1 2.366-1.973V11.6a.766.766 0 '
    '0 0 .388.676l5.815 3.355-2.02 1.168a.076.076 0 0 1-.071 '
    '0l-4.83-2.786A4.504 4.504 0 0 1 2.34 7.872zm16.597 '
    '3.855l-5.833-3.387L15.119 7.2a.076.076 0 0 1 .071 0l4.83 2.791a4.494 '
    '4.494 0 0 1-.676 8.105v-5.678a.79.79 0 0 '
    '0-.407-.667zm2.01-3.023l-.141-.085-4.774-2.782a.776.776 0 0 0-.785 '
    '0L9.409 9.23V6.897a.066.066 0 0 1 .028-.061l4.83-2.787a4.5 4.5 0 0 1 '
    '6.68 4.66zm-12.64 4.135l-2.02-1.164a.08.08 0 0 1-.038-.057V6.075a4.5 '
    '4.5 0 0 1 7.375-3.453l-.142.08L8.704 5.46a.795.795 0 0 '
    '0-.393.681zm1.097-2.365l2.602-1.5 2.607 1.5v2.999l-2.597 '
    '1.5-2.607-1.5z';

/// The agents of an item's chats (a GitHub item's or a Jira issue's;
/// three at most, then how many more); a click opens the newest.
class ChatMarks extends StatelessWidget {
  const new(this.daemon, this.chats, {super.key});

  final Daemon daemon;
  final List<ChatState> chats;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final n = chats.length;
    return Tap(
      onTap: () => daemon.select(chats.first.id),
      tooltip: n == 1 ? 'Open its chat' : 'Open its newest chat (it has $n)',
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final c in chats.take(3))
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: AgentMark(c.agent, size: 13),
            ),
          if (n > 3) Text('+${n - 3}', style: theme.ui(t.textMuted, size: 11)),
        ],
      ),
    );
  }
}
