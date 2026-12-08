import 'dart:math';

import 'package:nushi/flutter_ui.dart';

/// Where a reply box's bottom edge went when it opened: it stays there as
/// the box grows a line at a time, so the box grows upward, as Claude's.
/// A new one for each box opened.
class ReplyAnchor {
  double? bottom;
}

/// What floats over selected text (the selection toolbar, the reply box),
/// a child of the [Stack] the selection is placed in: centered just above
/// [at] (the selection's top and bottom middle, in the stack's box), or
/// below it when there is no room above, inside the box. With an [anchor]
/// (the reply box's) it keeps the bottom edge it first had. The
/// transcript's (`TranscriptSelection`) and a file's source's
/// (`SourceReply`).
class SelectionFloat extends StatelessWidget {
  const new({required this.at, required this.child, super.key, this.anchor});

  final Rect at;
  final ReplyAnchor? anchor;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: CustomSingleChildLayout(delegate: _Above(at, anchor), child: child),
  );
}

class _Above extends SingleChildLayoutDelegate {
  new(this.at, [this.anchor]);

  final Rect at;
  final ReplyAnchor? anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(
    maxWidth: max(0, c.maxWidth - 16),
    maxHeight: max(0, c.maxHeight - 8),
  );

  @override
  Offset getPositionForChild(Size size, Size child) {
    double inside(double y) =>
        y.clamp(4, max(4, size.height - child.height - 4));
    final double y;
    if (anchor?.bottom case final bottom?) {
      y = inside(bottom - child.height);
    } else {
      final above = at.top - child.height - 6;
      y = inside(above < 4 ? at.bottom + 6 : above);
      anchor?.bottom = y + child.height;
    }
    return Offset(
      (at.center.dx - child.width / 2).clamp(
        8,
        max(8, size.width - child.width - 8),
      ),
      y,
    );
  }

  @override
  bool shouldRelayout(_Above old) => old.at != at || old.anchor != anchor;
}
