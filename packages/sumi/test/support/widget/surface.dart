import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/render/code_text_element.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/sumi.dart';

import 'fakes.dart';

export 'package:sumi/src/widget/controller.dart' show highlightsOf, modelOf;

/// The test surface (C.4.2): line height 17 (12 × 1.45 rounded), so
/// V = 60 rows, overscan 10, R = 81.
const testSurface = Size(1000, 1020);

/// Rows in view on [testSurface].
const surfaceRows = 60;

/// Rows laid out a frame on [testSurface]: `V + 21`.
const surfaceBudget = 81;

/// The code font's family in tests; the VM's `loadTestFonts` loads it
/// (bundled JetBrains Mono), and elsewhere `flutter test` draws its own
/// test font in its place.
const testFamily = 'SumiTestMono';

/// The app's code style: 12 px with `height = round(12 × 1.45) / 12`, so
/// `lh` is 17 (B.2.1).
const testText = TextStyle(
  fontFamily: testFamily,
  fontSize: 12,
  height: 17 / 12,
  color: Color(0xFF1F2328),
  fontFeatures: [FontFeature.disable('liga'), FontFeature.disable('calt')],
);

/// The test theme's span styles: ink, italic, bold.
const _spanInks = [
  (0xFF8250DF, false, false),
  (0xFF0A3069, true, false),
  (0xFF116329, false, true),
];

/// A theme of invented colours, every field distinct so a test can tell
/// what painted; [spanStyles] defaults to three styles.
CodeTextTheme testTheme({
  TextStyle text = testText,
  List<SpanStyle>? spanStyles,
  Color? currentLine,
  Color background = const Color(0xFFFAFAF7),
  InkOnFill inkOnFill = InkOnFill.asPublished,
}) => CodeTextTheme(
  text: text,
  background: background,
  // A fresh list of fresh styles each call, as a host rebuilding its theme
  // makes them (B-THEME-1): equal, never one canonical constant.
  spanStyles:
      spanStyles ??
      [
        for (final (ink, italic, bold) in _spanInks)
          SpanStyle(Color(ink), italic: italic, bold: bold),
      ],
  lineNumber: const TextStyle(
    fontFamily: testFamily,
    fontSize: 12,
    height: 17 / 12,
    color: Color(0xFF8C959F),
  ),
  caretLineNumber: const Color(0xFF24292F),
  caret: const Color(0xFF0969DA),
  selection: const Color(0xFFB6D7FF),
  selectionUnfocused: const Color(0xFFDDE3EA),
  currentLine: currentLine,
  hit: const Color(0xFFFFE58F),
  current: const Color(0xFFFFB347),
  currentEdge: const Color(0xFFB35900),
  whitespace: const Color(0xFFC0C4C8),
  special: const Color(0xFFBF3989),
  specialFill: const Color(0xFFFFE3F1),
  indentGuide: const Color(0xFFE1E4E8),
  foldChevron: const Color(0xFF6E7781),
  foldChevronFolded: const Color(0xFF0550AE),
  foldChip: const Color(0xFFEAEEF2),
  foldChipText: const Color(0xFF57606A),
  foldHover: const Color(0xFFF0F3F6),
  inkOnFill: inkOnFill,
);

/// [testTheme] whose code does not read on its hit, current and
/// selection fills, so drawing on them builds ink paragraphs (B.3.3).
CodeTextTheme contrastTheme() {
  final base = testTheme();
  return testTheme(
    inkOnFill: ContrastInk({
      base.hit,
      base.current,
      base.selection,
      base.selectionUnfocused,
    }),
  );
}

/// A controller of [raw] on the test's `SyncExecutor`, disposed after
/// the test; [folds] are kept folds, held until the first scan.
CodeTextController testController(
  String raw, {
  bool readOnly = true,
  CodePlace? place,
  List<KeptFold> folds = const [],
  String? language,
  SyntaxFactory? syntax,
  int tabSize = 4,
}) {
  final c = CodeTextController(
    raw,
    readOnly: readOnly,
    place: place,
    folds: folds,
    language: language,
    syntax: syntax,
    tabSize: tabSize,
  );
  addTearDown(c.dispose);
  return c;
}

/// [child] on [testSurface] at pixel ratio 1, with the media query and
/// direction a `CodeText` needs and no app around it.
Future<void> pumpOnSurface(
  WidgetTester t,
  Widget child, {
  Size size = testSurface,
  TextScaler textScaler = TextScaler.noScaling,
}) async {
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(size: size, textScaler: textScaler),
        child: child,
      ),
    ),
  );
}

/// A `CodeText` of [controller] with [testTheme], pumped on the surface.
Future<void> pumpCode(
  WidgetTester t,
  CodeTextController controller, {
  bool wrap = true,
  bool whitespace = false,
  bool indentGuides = false,
  bool scrollPastEnd = false,
  EdgeInsets padding = EdgeInsets.zero,
  List<MarkSource> marks = const [],
  List<GutterColumn> gutters = const [],
  CodeTextTheme? theme,
  FocusNode? focusNode,
  void Function(CodeTap tap)? onSecondaryTap,
  ScrollController? verticalScroll,
  ScrollController? horizontalScroll,
  Size size = testSurface,
  TextScaler textScaler = TextScaler.noScaling,
}) => pumpOnSurface(
  t,
  CodeText(
    controller: controller,
    theme: theme ?? testTheme(),
    wrap: wrap,
    whitespace: whitespace,
    indentGuides: indentGuides,
    scrollPastEnd: scrollPastEnd,
    padding: padding,
    marks: marks,
    gutters: gutters,
    focusNode: focusNode,
    onSecondaryTap: onSecondaryTap,
    verticalScroll: verticalScroll,
    horizontalScroll: horizontalScroll,
  ),
  size: size,
  textScaler: textScaler,
);

/// The render box of the one `CodeText` pumped.
RenderCodeText codeBox(WidgetTester t) =>
    t.renderObject<RenderCodeText>(find.byType(CodeTextBox));

/// The first row's top line in view: the line at the top of the viewport.
int topLine(WidgetTester t) => codeBox(t).controller.place.topLine;

/// The test's executor: the fresh `SyncExecutor` the config sets.
SyncExecutor get testExecutor => debugDefaultExecutor! as SyncExecutor;

/// Runs every queued worker step, then pumps a frame so the controller's
/// highlight step lands what came back.
Future<void> settleWork(WidgetTester t) async {
  testExecutor.flush();
  await t.pump();
  testExecutor.flush();
  await t.pump();
}

/// The view's vertical scroll position.
ScrollPosition verticalOf(WidgetTester t) =>
    codeBox(t).vertical as ScrollPosition;

/// The view's horizontal scroll position.
ScrollPosition horizontalOf(WidgetTester t) =>
    codeBox(t).horizontal as ScrollPosition;
