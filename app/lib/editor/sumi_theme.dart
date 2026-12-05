import 'package:nushi/controls/transcript_find.dart' show findColors;
import 'package:nushi/editor/syntax.dart' show codeOnTintContrast;
import 'package:nushi/editor/whitespace_marks.dart' show whitespaceColor;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/contrast.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

// The code view's look (sumi's CodeTextTheme) from the app's tokens: the
// code font at the Files pane's size, the syntax colours by capture, the
// find's fills and the selection as the read-only source drew them, and
// code's ink on those fills kept readable (issue 117, ADR 0086). sumi
// holds no colour of its own; every one comes from here.

/// The code's size in the Files pane, as the read-only source and the
/// editor draw it; the window's text scaler applies on top, in the view.
const double codeTextSize = 12;

/// [context]'s code view theme: rebuilt equal from the same tokens, so a
/// view built again keeps every laid-out line (sumi's B-THEME-1).
CodeTextTheme codeTextTheme(BuildContext context) {
  final theme = NushiTheme.of(context);
  final t = theme.t;
  final find = findColors(t);
  final muted = whitespaceColor(t);
  return CodeTextTheme(
    text: theme.code(t.text, size: codeTextSize),
    background: t.base,
    spanStyles: [
      for (final c in Capture.values)
        SpanStyle(t.ink(c).color, italic: t.ink(c).italic, bold: t.ink(c).bold),
    ],
    lineNumber: theme.code(t.textMuted, size: codeTextSize),
    // The editor's caret line number, brighter than the rest.
    caretLineNumber: t.textSecondary,
    caret: t.text,
    selection:
        DefaultSelectionStyle.of(context).selectionColor ?? t.textSelection,
    hit: find.hit,
    current: find.now,
    currentEdge: find.edge,
    whitespace: muted,
    // A hidden character's box: a warning, not a faint tint.
    special: t.needs,
    specialFill: t.needsSoft,
    indentGuide: muted,
    foldChevron: t.textMuted,
    // A folded block is plain at a glance: its chevron and chip in the
    // accent, as a pill link's ink on its soft fill.
    foldChevronFolded: t.accentInk,
    foldChip: t.accentSoft,
    foldChipText: t.accentInk,
    foldHover: t.hover,
    inkOnFill: CodeOnFills(t.base),
  );
}

/// Code's ink on a fill sumi paints (a find's hit, the current match, the
/// selection): [codeOn] at [codeOnTintContrast] against the pane's
/// [background], the colours published for, as the read-only source kept
/// it (issue 117). Equal for an equal background, so a rebuilt theme
/// keeps the view's ink paragraphs.
@immutable
final class CodeOnFills implements InkOnFill {
  const new(this.background);

  /// What the code's colours were published for: the pane's fill.
  final Color background;

  @override
  Color inkOn(Color ink, Color fill) =>
      codeOn(ink, fill, background: background, floor: codeOnTintContrast);

  @override
  bool operator ==(Object other) =>
      other is CodeOnFills && other.background == background;

  @override
  int get hashCode => background.hashCode;
}
