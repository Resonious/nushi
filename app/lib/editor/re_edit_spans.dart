import 'dart:async';
import 'dart:typed_data';

import 'package:nushi/editor/source_spans.dart';
import 'package:nushi/editor/syntax.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings.dart' show tabSize;
import 'package:nushi/theme/theme.dart';
import 'package:re_editor/re_editor.dart';

/// The syntax colours of one file in re_editor's engine (ADR 0096), as the
/// preview's source has them (`SourceView`): the whole text highlighted
/// off the UI thread a moment after it changes; until then a line keeps
/// its spans while its text is as it was, at its index or as far from the
/// end. sumi's engine schedules its own (spec L3); this goes at S6 with
/// re_editor.
final class ReEditSpans {
  /// The colours of [path]'s text, for a controller set before the first
  /// [highlight].
  new(this.path);

  /// The file's path, its language read from it.
  final String path;

  /// The editor whose lines are coloured; its `spanBuilder` is [span].
  late final CodeLineEditingController controller;

  Timer? _soon;
  int _reads = 0;
  List<String> _lines = const [];
  List<Uint32List?> _spans = const [];
  bool _disposed = false;

  /// The text changed: highlighted again after a pause in typing.
  void changed() {
    _soon?.cancel();
    _soon = Timer(Waits.typing, highlight);
  }

  /// Highlights the whole text now, off the UI thread.
  void highlight() {
    final text = controller.codeLines.asString(TextLineBreak.lf);
    final language = sourceLanguage(path, text);
    if (language == null) return;
    final read = ++_reads;
    highlightSides(language, '', text).then((s) {
      if (read != _reads || _disposed || s[1] == null) return;
      _lines = text.split('\n');
      _spans = s[1]!;
      controller.forceRepaint();
    }).ignore();
  }

  /// Whether the syntax's spans came (tests wait for them).
  bool get highlighted => _lines.isNotEmpty;

  Uint32List? _spansAt(int i, String line) {
    if (i < _lines.length && _lines[i] == line) {
      return _spans.elementAtOrNull(i);
    }
    final j = i + _lines.length - controller.codeLines.length;
    if (j >= 0 && j < _lines.length && _lines[j] == line) {
      return _spans.elementAtOrNull(j);
    }
    return null;
  }

  /// re_editor's span builder: line [index] in its colours, with the
  /// file's tab stops and no ligatures.
  TextSpan span({
    required BuildContext context,
    required int index,
    required CodeLine codeLine,
    required TextSpan textSpan,
    required TextStyle style,
  }) {
    final t = NushiTheme.of(context).t;
    final line = codeLine.text;
    return TextSpan(
      style: style.copyWith(fontFeatures: _noLigatures),
      // re_editor draws with no text scaling.
      children: tabStops(
        spansOf(t, line, _spansAt(index, line)),
        fontSize: style.fontSize!,
        column: columnWidth(style, TextScaler.noScaling),
        tabSize: tabSize.value,
        spacing: style.letterSpacing ?? 0,
      ),
    );
  }

  /// Stops highlighting; a pass on its way lands nowhere.
  void dispose() {
    _disposed = true;
    _soon?.cancel();
  }
}

const _noLigatures = [FontFeature.disable('liga'), FontFeature.disable('calt')];
