import 'dart:async';
import 'dart:math';

import 'package:diff_view/diff_view.dart';
import 'package:flutter/scheduler.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/theme/contrast.dart';
import 'package:nushi/theme/theme.dart';

/// What Changes gives a diff whose change blocks stage one at a time (ADR
/// 0079's block amendment): a file with its `hunks` token set, in
/// Uncommitted of the chat's own folder.
class BlockStaging {
  const new({required this.states, required this.press});

  /// Each block's state in the index, as `blocks` are the file's as
  /// shown; null when only the whole file stages (staged, then changed
  /// again) or the file moved meanwhile.
  final Future<List<bool>?> Function(FileChange file, List<ChangeBlock> blocks)
  states;

  /// Stages block `block` of `blocks`, or with `on` false takes it out,
  /// and gives every block's state after.
  final Future<List<bool>> Function(
    FileChange file,
    List<ChangeBlock> blocks,
    int block, {
    required bool on,
  })
  press;
}

/// A diff document's change blocks as the daemon reads them: lines of the
/// HEAD text become lines of the work tree's, from 0, the end left out.
List<ChangeBlock> changeBlocks(DiffDocument doc) => [
  for (final b in doc.blocks)
    ChangeBlock(
      oldStart: b.old.start,
      oldEnd: b.old.end,
      newStart: b.neu.start,
      newEnd: b.neu.end,
    ),
];

/// A diff ([child], of [controller]) with a Stage or Unstage control at
/// the top right of each change block: a staged block wears a solid
/// Staged chip at all times, so staged and not are told apart at a
/// glance; under the pointer, or with the keyboard's focus, the chip
/// turns into Unstage, and an unstaged block shows Stage. Both are one
/// width, so nothing moves as they swap or are pressed. The control stays
/// in sight while its block runs past the top. A press waits on the
/// daemon (the control's spinner), then shows the block's new state.
class BlockStageButtons extends StatefulWidget {
  const new({
    required this.controller,
    required this.unified,
    required this.file,
    required this.staging,
    required this.child,
    super.key,
  });

  final DiffViewController controller;

  /// Whether [child] is the unified view (else side by side).
  final bool unified;

  /// The file shown, its `hunks` set.
  final FileChange file;
  final BlockStaging staging;
  final Widget child;

  /// The controls' width: Unstage's, with its icon, at a compact size.
  static const width = 96.0;

  /// From the box's right edge: clear of the scrollbar.
  static const right = 14.0;

  @override
  State<BlockStageButtons> createState() => _BlockStageButtonsState();
}

class _BlockStageButtonsState extends State<BlockStageButtons> {
  /// The pointer, in this box; null when it's elsewhere.
  final _pointer = ValueNotifier<Offset?>(null);

  /// Bumped when the rows move: the diff scrolled or its inlays changed.
  final _moved = ValueNotifier<int>(0);

  /// The block whose control has the keyboard's focus.
  final _focused = ValueNotifier<int?>(null);

  /// The blocks whose press is under way: their control stays in sight,
  /// its spinner showing, wherever the pointer goes.
  final _running = <int>{};

  Listenable? _watched;
  List<bool>? _states;
  List<ChangeBlock> _blocks = const [];

  /// What [_states] were read for: the file's token and staged state.
  (String, String)? _read;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _watch();
    unawaited(_readStates());
  }

  @override
  void didUpdateWidget(BlockStageButtons old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller || old.unified != widget.unified) {
      _watch();
    }
    // A reload's new token, or the whole file staged from the list.
    if (old.controller != widget.controller ||
        _read != (widget.file.hunks, widget.file.staged)) {
      unawaited(_readStates());
    }
  }

  /// Follows the view's rows; its panes have no place until laid out, so
  /// the controls are placed once more after that frame.
  void _watch() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _moved.value++;
    });
    _watched?.removeListener(_rowsMoved);
    final c = widget.controller;
    _watched = Listenable.merge([
      c.geometryChanges,
      if (widget.unified)
        c.unifiedScroll
      else ...[
        c.scroll(PaneSide.old),
        c.scroll(PaneSide.neu),
      ],
    ])..addListener(_rowsMoved);
  }

  /// The diff measures its rows while it lays out: the controls follow
  /// after that frame.
  void _rowsMoved() {
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      _moved.value++;
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _moved.value++;
    });
  }

  /// Reads which blocks are staged: none or all from the file's own
  /// state, else from the daemon.
  Future<void> _readStates() async {
    final f = widget.file;
    _read = (f.hunks, f.staged);
    _blocks = changeBlocks(widget.controller.document);
    final asked = ++_asked;
    final states = switch (f.staged) {
      '' => List.filled(_blocks.length, false),
      'all' => List.filled(_blocks.length, true),
      _ => null,
    };
    if (states != null) {
      _states = states;
      return;
    }
    List<bool>? got;
    try {
      got = await widget.staging.states(f, _blocks);
    } on Object {
      got = null; // no controls; the file's checkbox still stages it
    }
    if (mounted && asked == _asked) setState(() => _states = got);
  }

  Future<void> _press(int block, {required bool on}) async {
    setState(() => _running.add(block));
    final List<bool> got;
    try {
      got = await widget.staging.press(widget.file, _blocks, block, on: on);
    } finally {
      if (mounted) setState(() => _running.remove(block));
    }
    if (!mounted) return;
    setState(() {
      _states = got;
      _asked++; // an older read's answer is older than this
    });
  }

  @override
  void dispose() {
    _watched?.removeListener(_rowsMoved);
    _pointer.dispose();
    _moved.dispose();
    _focused.dispose();
    super.dispose();
  }

  /// Where line [line] of [side] is in the box now, or null when it isn't
  /// laid out.
  double? _y(PaneSide side, int line) =>
      widget.controller.viewportYOfLine(side, line);

  /// Block [b]'s top and bottom in the box, or null when not laid out.
  (double, double)? _span(DiffBlock b) {
    final line = widget.controller.resources.lineHeight;
    final tops = [
      if (!b.old.isEmpty) _y(PaneSide.old, b.old.start),
      if (!b.neu.isEmpty) _y(PaneSide.neu, b.neu.start),
    ].nonNulls;
    final bottoms = [
      if (!b.old.isEmpty) _y(PaneSide.old, b.old.end - 1),
      if (!b.neu.isEmpty) _y(PaneSide.neu, b.neu.end - 1),
    ].nonNulls;
    if (tops.isEmpty || bottoms.isEmpty) return null;
    return (tops.reduce(min), bottoms.reduce(max) + line);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    opaque: false,
    onHover: (e) => _pointer.value = e.localPosition,
    onExit: (_) => _pointer.value = null,
    child: LayoutBuilder(
      builder: (context, box) => Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          ListenableBuilder(
            listenable: Listenable.merge([_pointer, _moved, _focused]),
            builder: (context, _) =>
                Stack(children: _controls(context, box.maxHeight)),
          ),
        ],
      ),
    ),
  );

  List<Widget> _controls(BuildContext context, double height) {
    final states = _states;
    final doc = widget.controller.document;
    if (states == null || states.length != doc.blocks.length) return const [];
    const h = 26.0; // a compact control's height
    final pointer = _pointer.value;
    return [
      for (final b in doc.blocks)
        if (_span(b) case (final top, final bottom)
            when bottom > 0 && top < height)
          Positioned(
            key: ValueKey(b.index),
            right: BlockStageButtons.right,
            // In sight while the block runs past the top, until its
            // bottom takes it up.
            top: top >= 0 ? top : min(0, bottom - h),
            child: _control(
              context,
              b.index,
              staged: states[b.index],
              shown:
                  _running.contains(b.index) ||
                  _focused.value == b.index ||
                  pointer != null &&
                      pointer.dy >= top &&
                      pointer.dy < max(bottom, top + h),
            ),
          ),
    ];
  }

  Widget _control(
    BuildContext context,
    int block, {
    required bool staged,
    required bool shown,
  }) {
    final t = NushiTheme.of(context).t;
    final button = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (has) {
        if (has) {
          _focused.value = block;
        } else if (_focused.value == block) {
          _focused.value = null;
        }
      },
      child: Button(
        key: ValueKey('block-stage-$block'),
        label: staged ? 'Unstage' : 'Stage',
        icon: staged ? Icons.remove : Icons.add,
        tooltip: staged
            ? 'Take this change out of the index'
            : 'Stage this change alone',
        onPressed: () => _press(block, on: !staged),
      ),
    );
    // One shape whether shown or not, so the button keeps its focus and
    // its press under way as it shows: unseen until hovered or focused,
    // and no press lands on it then; a staged block's chip over it.
    return ControlScale(
      size: ControlSize.compact,
      child: SizedBox(
        width: BlockStageButtons.width,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            IgnorePointer(
              ignoring: !shown,
              child: Opacity(opacity: shown ? 1 : 0, child: button),
            ),
            if (staged && !shown)
              Positioned.fill(child: IgnorePointer(child: _StagedChip(t))),
          ],
        ),
      ),
    );
  }
}

/// A staged block's mark at rest: a check and Staged on a solid done
/// fill, which stands out of the diff's soft added and removed rows, in
/// the theme's base or onAccent, whichever reads better on it.
class _StagedChip extends StatelessWidget {
  const new(this.t);

  final Tokens t;

  @override
  Widget build(BuildContext context) {
    final ink = contrast(t.base, t.done) >= contrast(t.onAccent, t.done)
        ? t.base
        : t.onAccent;
    return Container(
      key: const ValueKey('block-staged'),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.done,
        borderRadius: BorderRadius.circular(NushiTheme.control),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(Icons.check, size: 14, color: ink),
          Text(
            'Staged',
            style: NushiTheme.of(context)
                .ui(ink, size: 12, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
