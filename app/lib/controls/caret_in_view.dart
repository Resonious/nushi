import 'package:nushi/flutter_ui.dart';

/// Keeps the caret of the text field under [child] in sight after an edit
/// to [controller]'s text made in code: the line ⇧⏎ starts (`startLine`),
/// a completion, a message put back, a spelling fix. A field brings its
/// caret into view after what's typed or pasted, but not when its
/// controller's value is set, so in a box at its full height a line started
/// at the bottom stayed under its edge, the caret on it hidden. After the
/// frame, as the field does: only laid out does it know where the caret is.
/// Only while the field has the focus (a box out of sight isn't scrolled
/// to), and not while it scrolls (an edit the field reveals itself).
class CaretInView extends StatefulWidget {
  const new({required this.controller, required this.child, super.key});

  final TextEditingController controller;
  final Widget child;

  @override
  State<CaretInView> createState() => _CaretInViewState();
}

class _CaretInViewState extends State<CaretInView> {
  late String _text = widget.controller.text;
  bool _due = false; // a reveal waits for the frame

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(CaretInView old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_changed);
    widget.controller.addListener(_changed);
    _text = widget.controller.text;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  /// The text changed; the caret moving alone is the field's own.
  void _changed() {
    final text = widget.controller.text;
    if (text == _text) return;
    _text = text;
    if (_due) return;
    _due = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _due = false;
      if (mounted) _reveal();
    }, debugLabel: 'CaretInView');
  }

  void _reveal() {
    final field = _editable(context);
    if (field == null || !field.widget.focusNode.hasFocus) return;
    final caret = field.textEditingValue.selection;
    final scroll = field.renderEditable.offset;
    if (!caret.isValid ||
        scroll is ScrollPosition && scroll.isScrollingNotifier.value) {
      return;
    }
    field.bringIntoView(caret.extent);
  }

  /// The first text field under [context].
  static EditableTextState? _editable(BuildContext context) {
    EditableTextState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is EditableTextState) {
        found = e.state as EditableTextState;
        return;
      }
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
