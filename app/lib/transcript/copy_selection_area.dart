import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/copy_selection.dart';

/// A [SelectionArea] over [child] that copies as the transcript does: ⌘C
/// (Control and C too) and the menu's Copy in the setting's form
/// ([copySelectionAs]), ⇧⌘C and the menu's second Copy in the other
/// (selectionText). For the views that show Markdown outside a chat: a
/// `.md` preview, a GitHub issue, a pull request's description and
/// comments, a Jira issue.
class CopySelectionArea extends StatefulWidget {
  /// [child] selectable, copied as the transcript copies.
  const new({required this.child, super.key});

  final Widget child;

  @override
  State<CopySelectionArea> createState() => _CopySelectionAreaState();
}

class _CopySelectionAreaState extends State<CopySelectionArea> {
  final _area = GlobalKey<SelectionAreaState>();
  late final _focus = FocusNode(debugLabel: 'selection', onKeyEvent: _key);
  String _selected = '';

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// What is selected in [form]; the selection's own text where none of
  /// it is laid out to read.
  String _text(CopyForm form) {
    final box = _area.currentContext?.findRenderObject();
    final text = box == null ? '' : selectionText(box, form);
    return text.isEmpty ? _selected : text;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) => copyKeys(
    e,
    form: copySelectionAs.value,
    text: (form) => _selected.isEmpty ? '' : _text(form),
    control: true,
  );

  @override
  Widget build(BuildContext context) => SelectionArea(
    key: _area,
    focusNode: _focus,
    onSelectionChanged: (c) => _selected = c?.plainText ?? '',
    contextMenuBuilder: (context, region) =>
        AdaptiveTextSelectionToolbar.buttonItems(
          anchors: region.contextMenuAnchors,
          buttonItems: selectionMenuItems(
            region,
            form: copySelectionAs.value,
            text: _text,
          ),
        ),
    child: widget.child,
  );
}
