/// Code blocks written inside code blocks with fences of one length, read
/// as nested (ADR 0155): what a paste of a reply into a block of one's
/// own, or a model, writes.
library;

import 'package:flutter/foundation.dart';
import 'package:markdown_view/src/fence.dart';

/// A code block whose fences [widenedFences] lengthens: where its opening
/// fence's run starts, where its closing one's does (null while it's still
/// streaming in), the run as written and the run it gets.
typedef WidenedFence = ({int open, int? close, String from, String to});

/// How many lines [widenedFences] has read, for tests of its cost.
@visibleForTesting
int debugNestedFenceLines = 0;

/// The code blocks of [text] that hold a block of their own written with
/// fences too short to nest: inside a block, a line that opens one with an
/// info string (CommonMark reads it as code) starts an inner block, and the
/// bare fence after it closes that one, not the outer. Each such outer
/// block's fences become one longer than any run inside it ([fenceFor]),
/// so the parser reads it as its writer meant.
///
/// Only then: a block with no such line reads as CommonMark has it, and so
/// does one this reading never closes (it goes on as CommonMark reads it,
/// and so does the rest of [text]), unless it is [streaming] in, when its
/// opening fence alone is lengthened, as its closing fence is still to
/// come. A bare fence inside a bare block can't be told from the end of
/// the outer one and is left to CommonMark too. One pass over the lines,
/// none for text without a fence.
List<WidenedFence> widenedFences(String text, {bool streaming = false}) {
  if (!_anyFence.hasMatch(text)) return const [];
  final out = <WidenedFence>[];
  String? run; // the open block's fence
  var open = 0; // where its run starts
  var body = 0; // where its first line starts
  var depth = 0; // the inner blocks open in it
  var nested = false; // it has had one
  var at = 0;
  while (true) {
    debugNestedFenceLines++;
    final nl = text.indexOf('\n', at);
    final end = nl < 0 ? text.length : nl;
    final line = text.substring(at, end);
    if (run == null) {
      run = openingFence(line);
      if (run != null) {
        open = at + line.indexOf(run[0]);
        body = nl < 0 ? text.length : nl + 1;
        depth = 0;
        nested = false;
      }
    } else if (closesFence(line, run)) {
      if (depth > 0) {
        depth--;
      } else {
        if (nested) {
          out.add((
            open: open,
            close: at + line.indexOf(run[0]),
            from: run,
            to: _widened(text, body, at, run),
          ));
        }
        run = null;
      }
    } else if (openingFence(line) case final f?
        when f[0] == run[0] && f.length >= run.length) {
      // Not a closing fence, so it has an info string: an inner block.
      depth++;
      nested = true;
    }
    if (nl < 0) break;
    at = nl + 1;
  }
  if (run != null && nested && streaming) {
    out.add((
      open: open,
      close: null,
      from: run,
      to: _widened(text, body, text.length, run),
    ));
  }
  return out;
}

/// Three backticks or tildes anywhere: a regular expression finds them
/// in a long text many times faster than two `contains`.
final _anyFence = RegExp('```|~~~');

String _widened(String text, int start, int end, String run) =>
    run[0] * (longestFenceRun(text, start, end, run[0]) + 1);

/// [text] with [widened]'s fences lengthened, and where each lengthening
/// went (its place in [text], how many characters it added), in order.
(String, List<(int, int)>) widen(String text, List<WidenedFence> widened) {
  if (widened.isEmpty) return (text, const []);
  final out = StringBuffer();
  final shifts = <(int, int)>[];
  var from = 0;
  void put(int at, String was, String to) {
    out
      ..write(text.substring(from, at))
      ..write(to);
    shifts.add((at, to.length - was.length));
    from = at + was.length;
  }

  for (final w in widened) {
    put(w.open, w.from, w.to);
    if (w.close case final close?) {
      // The closing fence's run as written, at least as long as the open's.
      var n = 0;
      while (close + n < text.length && text[close + n] == w.from[0]) {
        n++;
      }
      put(close, w.from[0] * n, n >= w.to.length ? w.from[0] * n : w.to);
    }
  }
  out.write(text.substring(from));
  return (out.toString(), shifts);
}

/// [offset] in the text [widen] was given, in the text it made, by its
/// [shifts].
int shifted(int offset, List<(int, int)> shifts) {
  var to = offset;
  for (final (at, added) in shifts) {
    if (at >= offset) break;
    to += added;
  }
  return to;
}
