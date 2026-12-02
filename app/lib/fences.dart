import 'package:flutter/services.dart';
import 'package:markdown_view/markdown_view.dart';

/// The box's code blocks kept whole as fenced text goes into them
/// (docs/chats.md's The box): a block's own fences are lengthened, in the
/// same edit, so what's inside can't close it ([keptFences]). Not in
/// command mode ([isCommand]).
class FenceKeeper extends TextInputFormatter {
  /// The keeper for a box whose text is a command when [isCommand] says.
  new({required this.isCommand});

  /// Whether a text is a command's (ADR 0148), which has no Markdown.
  final bool Function(String text) isCommand;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (isCommand(oldValue.text) || isCommand(newValue.text)) return newValue;
    return keptFences(oldValue, newValue) ?? newValue;
  }
}

/// A line of a text: where it starts, where it ends (its line break),
/// and its text.
typedef _Line = ({int start, int end, String text});

Iterable<_Line> _lines(String text, [int from = 0]) sync* {
  var at = from;
  while (at <= text.length) {
    final nl = text.indexOf('\n', at);
    final end = nl < 0 ? text.length : nl;
    yield (start: at, end: end, text: text.substring(at, end));
    if (nl < 0) return;
    at = nl + 1;
  }
}

/// Where [line]'s fence run starts in its text.
int _runAt(_Line line, String fence) =>
    line.start + line.text.indexOf(fence[0]);

/// [now] with its fences kept, when [old] to [now] is an edit that needs
/// it, else null. Two edits do:
///
/// * Text pasted into a fenced block that holds a run of the block's
///   fence as long as its fence at a line's start: the block's opening
///   fence, and its closing one when it has one, become one longer than
///   any run inside ([fenceFor]).
/// * A fence typed on a line of its own (its third backtick or tilde)
///   that ends a block holding blocks of its own, by the reading the
///   transcript draws with ([widenedFences]): both of that block's fences
///   are lengthened the same way. Or, inside a block whose fence is longer
///   (one a paste lengthened), one that would end it but is too short and
///   closes no block inside: it gets the block's length.
///
/// Fences inside the block are never touched. The caret stays where the
/// edit left it, in the same text.
TextEditingValue? keptFences(TextEditingValue old, TextEditingValue now) {
  if (now.composing.isValid && !now.composing.isCollapsed) return null;
  final s = old.selection;
  if (!s.isValid) return null;
  final added = now.text.length - old.text.length + (s.end - s.start);
  if (added <= 0 || s.start + added > now.text.length) return null;
  final put = now.text.substring(s.start, s.start + added);
  if (!put.contains('`') && !put.contains('~')) return null;
  if (now.text != old.text.replaceRange(s.start, s.end, put)) return null;
  final widened = put.length == 1
      ? _typed(now.text, s.start)
      : _pasted(old.text, now.text, s.start, s.end);
  if (widened == null) return null;
  final (text, shifts) = widen(now.text, [widened]);
  return now.copyWith(
    text: text,
    selection: now.selection.copyWith(
      baseOffset: shifted(now.selection.baseOffset, shifts),
      extentOffset: shifted(now.selection.extentOffset, shifts),
    ),
    composing: TextRange.empty,
  );
}

/// The open block at [at] in [text], read from its start: where its fence
/// run starts, the run, and where its first line starts; or null.
({int open, String fence, int body})? _openAt(String text, int at) {
  ({int open, String fence, int body})? block;
  for (final line in _lines(text)) {
    if (line.start >= at) break;
    if (block == null) {
      if (openingFence(line.text) case final f?) {
        block = (open: _runAt(line, f), fence: f, body: line.end + 1);
      }
    } else if (closesFence(line.text, block.fence)) {
      block = null;
    }
  }
  return block;
}

/// A paste of [old]'s [start] to [end] that made [now].
WidenedFence? _pasted(String old, String now, int start, int end) {
  final lineStart = start == 0 ? 0 : old.lastIndexOf('\n', start - 1) + 1;
  final block = _openAt(old, lineStart);
  if (block == null) return null;
  final fence = block.fence;
  // Its closing fence, after the paste.
  int? close;
  for (final line in _lines(old, lineStart)) {
    if (!closesFence(line.text, fence)) continue;
    final at = _runAt(line, fence);
    if (at >= end) {
      final moved = at + now.length - old.length;
      final from = now.lastIndexOf('\n', moved - 1) + 1;
      final nl = now.indexOf('\n', moved);
      final text = now.substring(from, nl < 0 ? now.length : nl);
      if (closesFence(text, fence)) close = moved;
    }
    break;
  }
  final inside = close == null
      ? now.length
      : now.lastIndexOf('\n', close - 1) + 1;
  final longest = longestFenceRun(now, block.body, inside, fence[0]);
  if (longest < fence.length) return null;
  return (
    open: block.open,
    close: close,
    from: fence,
    to: fence[0] * (longest + 1),
  );
}

/// A fence's last character typed at [at] in [text].
WidenedFence? _typed(String text, int at) {
  final from = at == 0 ? 0 : text.lastIndexOf('\n', at - 1) + 1;
  final nl = text.indexOf('\n', from);
  final line = (
    start: from,
    end: nl < 0 ? text.length : nl,
    text: text.substring(from, nl < 0 ? text.length : nl),
  );
  final run = openingFence(line.text);
  if (run == null || run.length != 3 || !closesFence(line.text, run)) {
    return null;
  }
  final here = _runAt(line, run);
  for (final w in widenedFences(text)) {
    if (w.open == here || w.close == here) return w;
  }
  return _shortClose(text, line, run, here);
}

/// [line], a bare fence [run] at [here], inside a block with a longer
/// fence that nothing after closes, and no block inside it open: it ends
/// that block, at the block's length.
WidenedFence? _shortClose(String text, _Line line, String run, int here) {
  final block = _openAt(text, line.start);
  if (block == null ||
      block.fence[0] != run[0] ||
      block.fence.length <= run.length) {
    return null;
  }
  // The blocks inside, read as Markdown would read them on their own.
  String? inner;
  for (final l in _lines(text.substring(0, line.start), block.body)) {
    if (inner == null) {
      inner = openingFence(l.text);
    } else if (closesFence(l.text, inner)) {
      inner = null;
    }
  }
  if (inner != null && closesFence(line.text, inner)) return null;
  for (final l in _lines(text, line.end + 1)) {
    if (closesFence(l.text, block.fence)) return null;
  }
  return (open: here, close: null, from: run, to: block.fence);
}
