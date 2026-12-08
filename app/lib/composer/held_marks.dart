import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/spelling/spell_check.dart';

/// Keeps [text]'s Markdown markers drawn as they were while a pointer
/// presses, drags or clicks again on [child] (its text field), and shows
/// or hides them for where the caret ended up once the clicks are done:
/// a double click's wait after the last one lifts (ADR 0160).
///
/// A click that puts the caret by a construct would show its markers at
/// once, and the line would shift under the pointer: the second click of
/// a double click, or a drag, would then land on other characters than
/// the ones it was over. Nothing for a controller that isn't a
/// [ComposerText].
class HeldMarks extends StatefulWidget {
  const new(this.text, {required this.child, super.key});

  final TextEditingController? text;
  final Widget child;

  @override
  State<HeldMarks> createState() => _HeldMarksState();
}

class _HeldMarksState extends State<HeldMarks> {
  var _down = 0;
  Timer? _settle;

  ComposerText? get _text => switch (widget.text) {
    final ComposerText text => text,
    _ => null,
  };

  void _pressed(PointerDownEvent _) {
    _down++;
    _settle?.cancel();
    _settle = null;
    _text?.holdMarks = true;
  }

  void _lifted(PointerEvent _) {
    if (_down > 0) _down--;
    if (_down > 0) return;
    _settle?.cancel();
    _settle = Timer(kDoubleTapTimeout, () {
      _settle = null;
      _text?.holdMarks = false;
    });
  }

  @override
  void didUpdateWidget(HeldMarks old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    if (old.text case final ComposerText text) text.holdMarks = false;
  }

  @override
  void dispose() {
    _settle?.cancel();
    _text?.releaseMarks();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _pressed,
    onPointerUp: _lifted,
    onPointerCancel: _lifted,
    child: widget.child,
  );
}
