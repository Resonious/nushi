import 'package:flutter/services.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';

/// ⌥Z (Alt+Z on Linux), while the preview has the focus and shows a
/// file's source: its lines wrap, or run on (VS Code's key for Word Wrap).
/// Not the app's: elsewhere ⌥Z types Ω.
const wrapKey = Cmd(
  LogicalKeyboardKey.keyZ,
  command: false,
  alt: true,
  id: 'wrap',
);

/// Wraps the lines of every preview's source, or stops wrapping them.
void toggleWrap() => wrapLines.value = !wrapLines.value;

/// What wrapping's palette row and the phone's button say: what they'll
/// do.
String wrapLabel({required bool wrap}) =>
    wrap ? 'Don’t wrap lines' : 'Wrap lines';

/// The green mark of a preview the daemon keeps current; its dot pulses
/// once each time [version] (the file as last sent) changes.
class LiveMark extends StatefulWidget {
  const new({super.key, this.size = 12, this.version});

  final double size;
  final Object? version;

  /// Its dot's side, and the gap between the dot and Live.
  static const dot = 6.0;
  static const gap = 5.0;

  @override
  State<LiveMark> createState() => _LiveMarkState();
}

class _LiveMarkState extends State<LiveMark>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    // design: a live mark's beat
    duration: const Duration(milliseconds: 500),
    value: 1,
  );
  late final Animation<double> _grow = _scale.animate(_pulse);

  // Up to 1.8 times its size and back, each way easing out.
  static final Animatable<double> _scale = TweenSequence([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.8,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 30,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.8,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 70,
    ),
  ]);

  @override
  void didUpdateWidget(LiveMark old) {
    super.didUpdateWidget(old);
    if (old.version != null &&
        !identical(old.version, widget.version) &&
        !reduceMotion(context)) {
      _pulse.forward(from: 0).ignore();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return tooltip(
      context,
      'Updates as the file changes',
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: LiveMark.gap,
        children: [
          ScaleTransition(
            scale: _grow,
            child: Container(
              width: LiveMark.dot,
              height: LiveMark.dot,
              decoration: BoxDecoration(color: t.done, shape: BoxShape.circle),
            ),
          ),
          Text('Live', style: theme.ui(t.done, size: widget.size)),
        ],
      ),
    );
  }
}
