import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';

/// A list's rows while the first answer is on its way: bars where a row's
/// key, title and details will be, never a blank view.
class RowsLoading extends StatelessWidget {
  const new({super.key});

  /// How many rows' bars it shows.
  static const _rows = 6;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return Semantics(
      label: 'Loading',
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        children: [
          for (var i = 0; i < _rows; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  skeletonBar(t, 72, 9),
                  // Titles of a few widths, as a list's are.
                  FractionallySizedBox(
                    widthFactor: const [0.8, 0.55, 0.7][i % 3],
                    child: skeletonBar(t, double.infinity, 11),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One bar of a skeleton, [width] by [height]: where a row's words will
/// be while the first answer is on its way.
Widget skeletonBar(Tokens t, double width, double height) => Container(
  width: width,
  height: height,
  decoration: BoxDecoration(
    color: t.lifted,
    borderRadius: BorderRadius.circular(NushiTheme.tag),
  ),
);

/// What a view says while what it shows is read: [waiting] in muted ink,
/// or once the read failed, [error] in the failure's.
class LoadingText extends StatelessWidget {
  const new(this.waiting, {super.key, this.error, this.size = 13});

  final String waiting;
  final String? error;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return Text(
      error ?? waiting,
      style: theme.ui(error == null ? t.textMuted : t.crashed, size: size),
    );
  }
}
