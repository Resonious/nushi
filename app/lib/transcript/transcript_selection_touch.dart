part of 'transcript_selection.dart';

/// What a touch on the transcript does to an open reply box, on the phone
/// above all: a drag scrolls and leaves it; a tap (the finger lifted within
/// [kTouchSlop] of where it went down, as TouchOutside tells one) closes it
/// only while it holds no text, so what was typed goes only with a send or
/// once it is deleted. A new selection under the box leaves its quote
/// while it holds text, and closes it while empty.
///
/// Every pointer but a mouse counts: a pen drags the transcript as a
/// finger does (the scroll behaviour's drag devices), so a pen's scroll
/// would lose a reply as a finger's did. A mouse's press closes the box at
/// once, as it always has; it scrolls with the wheel, not by a drag.
extension _Touch on _TranscriptSelectionState {
  /// A pointer [e] went down: whether an open reply box stays through it.
  /// A touch alone may be a tap, judged when it lifts; a second finger
  /// makes neither a tap.
  bool _touchDown(PointerDownEvent e) {
    _pointers.add(e.pointer);
    final keeps = e.kind != PointerDeviceKind.mouse && _replyTo != null;
    _tap = keeps && _pointers.length == 1
        ? (pointer: e.pointer, at: e.position)
        : null;
    return keeps;
  }

  /// A pointer [e] moved: past [kTouchSlop] it is a drag, whatever comes
  /// after (a scroll back to where it started isn't a tap).
  void _touchMoved(PointerMoveEvent e) {
    if (_tap case final tap? when tap.pointer == e.pointer) {
      if ((e.position - tap.at).distance > kTouchSlop) _tap = null;
    }
  }

  /// A pointer [e] went up: a tap with the box empty closes it.
  void _touchUp(PointerUpEvent e) {
    final tap = _tap;
    _touchGone(e);
    if (tap == null || tap.pointer != e.pointer || _replyTo == null) return;
    if ((e.position - tap.at).distance > kTouchSlop) return;
    if (!_typed) _closeToolbar();
  }

  /// The selection changed: one made with a pointer down (a long press, a
  /// handle's drag) is new, and closes a box still empty, as a press did
  /// before touch kept the box, so its menu offers Reply.
  void _touchSelected() {
    if (_pointers.isEmpty || _replyTo == null || _typed) return;
    if (_selected.trim().isNotEmpty) _closeToolbar();
  }

  /// A pointer [e] is gone (up or cancelled): it is no longer a tap.
  void _touchGone(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_tap?.pointer == e.pointer) _tap = null;
  }
}
