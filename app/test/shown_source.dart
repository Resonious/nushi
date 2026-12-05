import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/blame_gutter.dart' show BlameShown;
import 'package:nushi/editor/source_menu.dart' show SourceActions;
import 'package:nushi/editor/source_spans.dart' show defaultTabSize;
import 'package:nushi/editor/source_view.dart';
import 'package:nushi/editor/sumi_view.dart';
import 'package:nushi/flutter_ui.dart' show MenuItemButton;
import 'package:nushi/preview/preview.dart' show codeTextReadOnly;
import 'package:nushi/theme/theme.dart' show NushiTheme;
import 'package:sumi/sumi.dart';

export 'package:nushi/preview/preview.dart' show codeTextReadOnly;

// A read-only file's view in tests, under both of the desktop's views
// until re_editor goes (spec C.1.6, C.4.6): sumi's code view
// (`codeTextReadOnly` on) and `SourceView` (off, what a rollback brings
// back).

/// The source text the code view in [tester]'s tree shows, read from its
/// controller through the scope sumi's `CodeText` puts above its view:
/// painted source has no text widget for `find.text` to see (spec C.4.2).
/// The text's lines joined with `\n`.
String shownSource(WidgetTester tester) =>
    shownController(tester).document.text;

/// The controller of the code view in [tester]'s tree.
CodeTextController shownController(WidgetTester tester) {
  final inside = find
      .descendant(of: find.byType(CodeText), matching: find.byType(Focus))
      .first;
  return CodeText.maybeOf(tester.element(inside))!.controller;
}

/// A test run once in each read-only view, on each of [platforms]
/// (the test's own platform when null): sumi's code view first, then
/// `SourceView`.
final class CodeViews extends TestVariant<(TargetPlatform?, bool)> {
  const new([this.platforms]);

  /// [platforms]' platforms, each under both views.
  new of(TargetPlatformVariant platforms) : this(platforms.values);

  final Set<TargetPlatform>? platforms;

  @override
  Iterable<(TargetPlatform?, bool)> get values => [
    for (final p in platforms ?? const <TargetPlatform?>{null}) ...[
      (p, true),
      (p, false),
    ],
  ];

  @override
  String describeValue((TargetPlatform?, bool) value) =>
      [?value.$1?.name, if (value.$2) 'CodeText' else 'SourceView'].join(', ');

  @override
  Future<(TargetPlatform?, bool)> setUp((TargetPlatform?, bool) value) async {
    final was = (debugDefaultTargetPlatformOverride, codeTextReadOnly);
    if (value.$1 case final p?) debugDefaultTargetPlatformOverride = p;
    codeTextReadOnly = value.$2;
    return was;
  }

  @override
  Future<void> tearDown(
    (TargetPlatform?, bool) value,
    covariant (TargetPlatform?, bool) memento,
  ) async {
    debugDefaultTargetPlatformOverride = memento.$1;
    codeTextReadOnly = memento.$2;
  }
}

/// Both read-only views on the test's own platform.
const codeViews = CodeViews();

/// Both read-only views on the Mac.
const macCodeViews = CodeViews({TargetPlatform.macOS});

/// The read-only view the test's file shows in.
Finder get shownView =>
    find.byType(codeTextReadOnly ? CodeTextView : SourceView);

/// A read-only view of [text], built as the preview builds it.
Widget readOnlyView(
  String text, {
  required String path,
  Key? key,
  EdgeInsets? padding,
  bool wrap = true,
  int tabSize = defaultTabSize,
  bool guides = false,
  bool pastEnd = false,
  String? base,
  SourceActions? menu,
  BlameShown? blame,
}) => codeTextReadOnly
    ? CodeTextView(
        text,
        path: path,
        key: key,
        padding: padding,
        wrap: wrap,
        tabSize: tabSize,
        guides: guides,
        pastEnd: pastEnd,
        base: base,
        menu: menu,
        blame: blame,
      )
    : SourceView(
        text,
        path: path,
        key: key,
        padding: padding,
        wrap: wrap,
        tabSize: tabSize,
        guides: guides,
        pastEnd: pastEnd,
        base: base,
        menu: menu,
        blame: blame,
      );

/// Whether the shown text holds [part]: the code view's document, or a
/// `SourceView` line's text.
bool showsSource(WidgetTester tester, String part) => codeTextReadOnly
    ? find.byType(CodeText).evaluate().isNotEmpty &&
          shownSource(tester).contains(part)
    : find.textContaining(part, findRichText: true).evaluate().isNotEmpty;

/// The rect of the first line holding [part] on screen, from its text's
/// start: the code view's row (its first, when wrapped) or `SourceView`'s
/// line. Fails when no such line is in sight.
Rect lineOf(WidgetTester tester, String part, {int skip = 0}) {
  if (!codeTextReadOnly) {
    final f = find.textContaining(part, findRichText: true);
    return tester.getRect(f.at(skip));
  }
  final c = shownController(tester);
  final d = c.document;
  var at = -1;
  for (var i = 0; i <= skip; i++) {
    at = d.text.indexOf(part, at + 1);
    if (at < 0) fail('no "$part" in the shown text');
  }
  final line = d.lineAt(at);
  final rect = c.globalRectOfLines(line, line);
  if (rect == null) fail('line ${line + 1} is not in sight');
  final row = rect.height / rowsOf(tester, line);
  return Rect.fromLTWH(rect.left, rect.top, rect.width, row);
}

/// The rows [line] takes in the code view: its rect's height over the
/// view's line height.
int rowsOf(WidgetTester tester, int line) {
  final rect = shownController(tester).globalRectOfLines(line, line)!;
  return (rect.height / codeLineHeight(tester)).round();
}

/// The code view's line height: the theme's text style's, as sumi
/// forces it on every line.
double codeLineHeight(WidgetTester tester) {
  final style = tester.widget<CodeText>(find.byType(CodeText)).theme.text;
  return (style.height ?? 1) * (style.fontSize ?? 14);
}

/// The width of one column of the code view's monospaced text.
double codeColumn(WidgetTester tester) {
  final style = tester.widget<CodeText>(find.byType(CodeText)).theme.text;
  final p = TextPainter(
    text: TextSpan(text: '0', style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final w = p.width;
  p.dispose();
  return w;
}

/// A point in the middle of the row of [part]'s first character, in the
/// code view or in `SourceView` (where it is the line's start plus
/// [part]'s column in ASCII text, as a test's lines are).
Offset pointAt(WidgetTester tester, String part, {double dx = 0}) {
  final rect = lineOf(tester, part);
  if (!codeTextReadOnly) return rect.topLeft + Offset(dx, rect.height / 2);
  final d = shownController(tester).document;
  final at = d.text.indexOf(part);
  final column = at - d.lineStart(d.lineAt(at));
  return Offset(
    rect.left + column * codeColumn(tester) + dx,
    rect.top + rect.height / 2,
  );
}

/// The vertical scrolling of the read-only view in [tester]'s tree.
ScrollPosition shownScroll(WidgetTester tester) => tester
    .stateList<ScrollableState>(
      find.descendant(of: shownView, matching: find.byType(Scrollable)),
    )
    .map((s) => s.position)
    .firstWhere((p) => p.axis == Axis.vertical);

/// The source text holding [part] in either view: the code view whose
/// document holds it, or `SourceView`'s text (as `find.textContaining`,
/// with [findRichText] passed on).
Finder sourceText(String part, {bool findRichText = false}) => codeTextReadOnly
    ? find.byWidgetPredicate(
        (w) => w is CodeText && w.controller.document.text.contains(part),
        description: 'code view showing "$part"',
      )
    : find.textContaining(part, findRichText: findRichText);

/// Taps the first line holding [part]: `SourceView`'s line, or the code
/// view at [part]'s first character with the mouse, as a desktop's view
/// takes a press.
Future<void> tapSource(
  WidgetTester tester,
  String part, {
  int buttons = kPrimaryButton,
}) => codeTextReadOnly
    ? tester.tapAt(
        pointAt(tester, part, dx: 1),
        buttons: buttons,
        kind: PointerDeviceKind.mouse,
      )
    : tester.tap(
        find.textContaining(part, findRichText: true).first,
        buttons: buttons,
      );

/// The sideways scrolling of the read-only view in [tester]'s tree.
ScrollPosition shownAcross(WidgetTester tester) => tester
    .stateList<ScrollableState>(
      find.descendant(of: shownView, matching: find.byType(Scrollable)),
    )
    .map((s) => s.position)
    .firstWhere((p) => p.axis == Axis.horizontal);

/// Runs the code view's queued work (the test's `SyncExecutor`) frame by
/// frame until its highlighting has settled: what a golden or a render
/// of the code view waits on (spec C.4.4). Fails after 50 frames.
Future<void> settleSpans(WidgetTester tester) async {
  final executor = debugDefaultExecutor! as SyncExecutor;
  for (var i = 0; i < 50; i++) {
    executor.flush();
    await tester.pump();
    if (shownController(tester).debugSpansSettled) return;
  }
  fail("the code view's highlighting never settled");
}

/// Runs the work the code views queued (the test's `SyncExecutor`: the
/// fold and indent scan, highlighting) and the frames that take it in.
Future<void> flushWork(WidgetTester tester) async {
  final executor = debugDefaultExecutor! as SyncExecutor;
  for (var i = 0; i < 5; i++) {
    executor.flush();
    await tester.pump();
  }
}

/// The family the package's CJK test subset is loaded as.
const cjkTestFamily = 'Noto Sans Mono CJK JP (sumi test subset)';

/// Loads sumi's CJK test subset by path (the VM only; spec C.4.2), once
/// a test process, and has code fall back to it: a test has no system
/// fallback, so Japanese would draw as boxes. `startAfresh` takes the
/// fallback away again after each test.
Future<void> cjkFallback() async {
  if (!_cjkLoaded) {
    final bytes = File(
      '../packages/sumi/test/fonts/NotoSansMonoCJKjp-subset.otf',
    ).readAsBytesSync();
    final loader = FontLoader(cjkTestFamily)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _cjkLoaded = true;
  }
  NushiTheme.debugCodeFallback = const [cjkTestFamily];
}

bool _cjkLoaded = false;

/// The clipboard as a source's menu sees it: what it was given, in order;
/// a paste reads [pasted].
List<String> menuClipboard(WidgetTester tester, {String pasted = ''}) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => switch (call.method) {
      'Clipboard.setData' => () {
        copied.add((call.arguments as Map)['text'] as String);
      }(),
      'Clipboard.getData' => {'text': pasted},
      _ => null,
    },
  );
  return copied;
}

/// The open menu's row [label].
Finder menuItem(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(MenuItemButton));

/// Whether the open menu's row [label] can be picked.
bool menuItemOn(WidgetTester tester, String label) =>
    tester.widget<MenuItemButton>(menuItem(label)).onPressed != null;
