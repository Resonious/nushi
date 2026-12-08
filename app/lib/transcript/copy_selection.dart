import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/app_log.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/transcript/selection_lines.dart';

// What a selection copies, in either form, for any SelectionArea: as
// shown (the text with its lines, selectionLines) or as Markdown (drawn
// Markdown written back from what it was built from, other text escaped
// so it shows as it did). The menu's Copy items and ⌘C and ⇧⌘C are here
// too, so every area copies alike.

/// The two forms a selection copies in.
enum CopyForm {
  /// As Markdown: code keeps its backticks, a list its markers.
  markdown,

  /// As shown: the text with its lines, a bullet as `•`.
  shown;

  /// The form the second Copy item and ⇧⌘C give.
  CopyForm get other => this == markdown ? shown : markdown;

  /// The menu item that copies in this form when it's the other one.
  String get copyLabel =>
      this == markdown ? 'Copy as Markdown' : 'Copy as shown';
}

/// Writes what a selection holds of one body as Markdown, as
/// [selectedMarkdown] does.
typedef BodyMarkdown = String? Function(
  RenderMarkdownSource source, {
  required bool before,
  required bool after,
  CopyLog? log,
});

/// What is selected under [root], in [form]. A body of Markdown that
/// didn't match its parse is copied as shown, and [log] (the app's log
/// when null) gets a line saying so. A copy as Markdown that fails is
/// copied as shown too, that part or the whole, and logged with no text:
/// it is never lost, only plainer. [body] writes a body (a test's fails).
String selectionText(
  RenderObject root,
  CopyForm form, {
  CopyLog? log,
  @visibleForTesting BodyMarkdown body = selectedMarkdown,
}) {
  if (form == CopyForm.shown) return selectionLines(root);
  final logs = log ?? _appLog;
  try {
    final parts = <_Part>[];
    _walk(root, parts);
    final leaves = <_Part>[];
    void flatten(_Part p) =>
        p is _Quote ? p.parts.forEach(flatten) : leaves.add(p);
    parts.forEach(flatten);
    final holds = [for (final l in leaves) l.holds];
    final first = holds.indexOf(true);
    final last = holds.lastIndexOf(true);
    if (first < 0) return '';
    final w = _Writer(leaves, first, last, logs, body);
    return joinMarkdown([for (final p in parts) w.write(p)]);
  } on Object catch (e) {
    _failed(logs, e, 'selection');
    return selectionLines(root);
  }
}

void _appLog(String message, Map<String, String> attrs) =>
    appLog.warn(message, attrs);

/// Logs that a copy as Markdown failed: the error's type and where, never
/// the text (ADR 0038).
void _failed(CopyLog log, Object e, String where, [int? chars]) =>
    log('copy as Markdown failed, copied as shown', {
      'error': e.runtimeType.toString(),
      'where': where,
      if (chars != null) 'chars': '$chars',
    });

/// Marks [child], a reply card's quote, so a copy as Markdown writes it
/// quoted (`> ` before each line) when the selection reaches out of it.
class QuoteMark extends SingleChildRenderObjectWidget {
  /// [child] marked as a quote.
  const new({required Widget super.child, super.key});

  @override
  RenderQuoteMark createRenderObject(BuildContext context) => RenderQuoteMark();
}

/// [QuoteMark]'s render object: its child as it is.
class RenderQuoteMark extends RenderProxyBox;

/// [region]'s own menu items with its Copy made two: Copy in [form] and
/// Copy in the other form, each copying [text] of its form. The menu
/// closes after either, as the platform's Copy does, and on Android the
/// selection goes too.
List<ContextMenuButtonItem> selectionMenuItems(
  SelectableRegionState region, {
  required CopyForm form,
  required String Function(CopyForm form) text,
}) => [
  for (final item in region.contextMenuButtonItems)
    if (item.type == ContextMenuButtonType.copy)
      ...copyMenuItems(region, form: form, text: text)
    else
      item,
];

/// The two Copy items of [region]'s menu (selectionMenuItems), for a menu
/// of its own, as touch's with Side chat and Reply.
List<ContextMenuButtonItem> copyMenuItems(
  SelectableRegionState region, {
  required CopyForm form,
  required String Function(CopyForm form) text,
}) {
  VoidCallback copying(CopyForm f) => () {
    // The menu closes at once, as the platform's Copy does.
    // design: a menu item's press takes no Future
    unawaited(Clipboard.setData(ClipboardData(text: text(f))));
    switch (defaultTargetPlatform) {
      case TargetPlatform.android || TargetPlatform.fuchsia:
        region.clearSelection();
      case TargetPlatform.iOS:
        region.hideToolbar(false);
      case TargetPlatform.linux ||
          TargetPlatform.macOS ||
          TargetPlatform.windows:
        region.hideToolbar();
    }
  };
  return [
    ContextMenuButtonItem(
      type: ContextMenuButtonType.copy,
      onPressed: copying(form),
    ),
    ContextMenuButtonItem(
      label: form.other.copyLabel,
      onPressed: copying(form.other),
    ),
  ];
}

/// ⌘C copies [text] of [form], ⇧⌘C of the other; Control for ⌘ too with
/// [control]. Handled once it copied: nothing selected ([text] gives '')
/// leaves the key to others.
KeyEventResult copyKeys(
  KeyEvent e, {
  required CopyForm form,
  required String Function(CopyForm form) text,
  bool control = false,
}) {
  final keys = HardwareKeyboard.instance;
  if (e is KeyUpEvent ||
      e.logicalKey != LogicalKeyboardKey.keyC ||
      !(keys.isMetaPressed || control && keys.isControlPressed)) {
    return KeyEventResult.ignored;
  }
  final copied = text(keys.isShiftPressed ? form.other : form);
  if (copied.isEmpty) return KeyEventResult.ignored;
  unawaited(Clipboard.setData(ClipboardData(text: copied)));
  return KeyEventResult.handled;
}

/// A part of what's under a selection's root, in order.
sealed class _Part {
  /// Whether the selection takes any of it.
  bool get holds;
}

/// A body of drawn Markdown.
final class _Body extends _Part {
  new(this.source);

  final RenderMarkdownSource source;

  @override
  late final bool holds = holdsSelection(source);
}

/// Paragraphs of other text, one after another.
final class _Shown extends _Part {
  final paragraphs = <RenderParagraph>[];

  @override
  late final bool holds = paragraphs.any((p) => selectedIn(p).isNotEmpty);
}

/// A reply card's quote, and what's in it.
final class _Quote extends _Part {
  final parts = <_Part>[];

  @override
  late final bool holds = parts.any((p) => p.holds);
}

void _walk(RenderObject o, List<_Part> into) {
  switch (o) {
    case RenderMarkdownSource():
      into.add(_Body(o));
    case RenderQuoteMark():
      final quote = _Quote();
      o.visitChildren((c) => _walk(c, quote.parts));
      into.add(quote);
    case RenderParagraph():
      if (o.registrar == null) return;
      if (into.lastOrNull case final _Shown shown) {
        shown.paragraphs.add(o);
      } else {
        into.add(_Shown()..paragraphs.add(o));
      }
    default:
      o.visitChildren((c) => _walk(c, into));
  }
}

/// One copy as Markdown: [leaves] the parts in order (a quote's opened),
/// the selection from [first] to [last] of them.
class _Writer {
  new(this.leaves, this.first, this.last, this.log, this.bodyMarkdown) {
    for (final (i, p) in leaves.indexed) {
      _index[p] = i;
    }
  }

  final List<_Part> leaves;
  final _index = Map<_Part, int>.identity();
  final int first;
  final int last;
  final CopyLog log;
  final BodyMarkdown bodyMarkdown;

  String write(_Part p) => switch (p) {
    _Body(:final source) => _body(p, source),
    _Shown(:final paragraphs) when p.holds => _escaped(
      paragraphLines(paragraphs),
    ),
    _Shown() => '',
    _Quote() => _quote(p),
  };

  String _body(_Part p, RenderMarkdownSource source) {
    final i = _index[p]!;
    String? written;
    try {
      written = bodyMarkdown(
        source,
        before: first < i,
        after: last > i,
        log: log,
      );
    } on Object catch (e) {
      _failed(log, e, source.kind.name, source.data.length);
    }
    return written ?? _escaped(selectionLines(source));
  }

  /// [shown] escaped to show as it is (markdownOfShown), or as it is
  /// should that fail.
  String _escaped(String shown) {
    try {
      return markdownOfShown(shown);
    } on Object catch (e) {
      _failed(log, e, 'shown', shown.length);
      return shown;
    }
  }

  /// Its parts' Markdown, quoted unless the selection is wholly inside.
  String _quote(_Quote q) {
    final inner = joinMarkdown([for (final p in q.parts) write(p)]).trim();
    if (inner.isEmpty) return '';
    final at = [for (final p in q.parts) ..._leavesOf(p)];
    final inside =
        at.isNotEmpty && _index[at.first]! <= first && _index[at.last]! >= last;
    if (inside) return inner;
    return inner.split('\n').map((l) => l.isEmpty ? '>' : '> $l').join('\n');
  }

  Iterable<_Part> _leavesOf(_Part p) =>
      p is _Quote ? p.parts.expand(_leavesOf) : [p];
}
