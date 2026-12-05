import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/disclosure.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/paced.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/fold_marks.dart';
import 'package:nushi/transcript/folds.dart';
import 'package:nushi/transcript/thought_line.dart';

/// The agent's thinking: a dim "Thinking…" line that opens to the
/// thoughts, shining while they stream ([live]), the newest sentence
/// under it while folded ([ThoughtLine]). Once done, "Thought for 12s",
/// as long as the app watched it stream; "Thought" for one it loaded.
class ThoughtView extends StatefulWidget {
  const new(this.item, {required this.live, super.key});

  final Item item;
  final bool live;

  @override
  State<ThoughtView> createState() => _ThoughtViewState();
}

class _ThoughtViewState extends State<ThoughtView> {
  late DateTime? _since = widget.live ? DateTime.now() : null;
  Duration? _took;

  @override
  void didUpdateWidget(ThoughtView old) {
    super.didUpdateWidget(old);
    if (widget.live) _since ??= DateTime.now();
    if (old.live && !widget.live && _since != null) {
      _took = DateTime.now().difference(_since!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.live;
    final took = _took;
    // Its words come as a message's do, paced ([Paced]).
    return Paced(
      widget.item.text,
      live: live,
      builder: (context, shown) => Folded(
        id: widget.item.id,
        live
            ? 'Thinking…'
            : took == null
            ? 'Thought'
            : 'Thought for ${elapsed(took)}',
        widget.item.text,
        live: live,
        shown: shown,
        line: _since == null
            ? null
            : (style) => ThoughtLine(
                shown?.text ?? widget.item.text,
                live: live,
                style: style,
              ),
      ),
    );
  }
}

/// What streamed of a response the model's safeguards stopped (the agent
/// dropped it and went on): folded and dim, above the agent's notice.
class StoppedView extends StatelessWidget {
  const new(this.item, {super.key});

  final Item item;

  @override
  Widget build(BuildContext context) =>
      Folded('Stopped by safeguards', item.text, live: false, id: item.id);
}

/// A dim, italic [label] that opens to [text], shining while [live]; folded,
/// [line] under it, in its style. Open, the text is set in under the label,
/// past its chevron: its italics and its indent tell it from the agent's
/// own words, with no bar down its side (ADR 0111).
class Folded extends StatefulWidget {
  const new(
    this.label,
    this.text, {
    required this.live,
    super.key,
    this.line,
    this.shown,
    this.id,
  });

  /// Its item's id: opened by hand, it's kept open across launches.
  final String? id;

  final String label;
  final String text;
  final bool live;
  final Widget Function(TextStyle style)? line;

  /// While [text] is paced, what of it shows, opened.
  final Shown? shown;

  @override
  State<Folded> createState() => _FoldedState();
}

class _FoldedState extends State<Folded> implements FoldControl {
  /// The chat whose transcript it's in: opened by hand there, it's kept
  /// open across launches (`folds.dart`).
  late final String? _chat = FoldScope.of(context);
  late bool _open = keptOpen(_chat, [?widget.id]);

  void _toggle() {
    setState(() => _open = !_open);
    if (widget.id case final id?) keepFold(_chat, id, open: _open);
  }

  @override
  bool get open => _open;

  @override
  set open(bool value) {
    if (value != _open) _toggle();
  }

  /// Where the label's words start: past the chevron and its gap.
  static const _indent = 20.0;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final style = theme
        .ui(theme.t.textMuted)
        .copyWith(fontStyle: FontStyle.italic);
    return FoldMark(
      this,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FoldedMarks(
            text: _open ? '' : widget.text,
            builder: (context, found) => Tap(
              onTap: _toggle,
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  TurnChevron(open: _open),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Shine(
                        on: widget.live,
                        child: Text(widget.label, style: style),
                      ),
                      FoundCount(found),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // The newest sentence folds away as the thoughts open in its place.
          if (widget.line case final line?)
            FoldMark(
              this,
              part: FoldPart.shut,
              child: Disclosure(
                open: !_open,
                child: Padding(
                  padding: const EdgeInsets.only(left: _indent),
                  child: line(style),
                ),
              ),
            ),
          FoldMark(
            this,
            part: FoldPart.body,
            child: Disclosure(
              open: _open,
              child: Padding(
                padding: const EdgeInsets.only(
                  left: _indent,
                  top: 2,
                  bottom: 2,
                ),
                child: switch (widget.shown) {
                  final shown? => Text.rich(pacedSpan(shown, style)),
                  null => Text(widget.text, style: style),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
