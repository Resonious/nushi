import 'package:nushi/controls/path_bar.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';

/// The block under a settings page's title that says what the page shows
/// (Skills', MCP servers'): the agents' [tabs] on a row of their own, if
/// the page is one agent's; under them the folder's [PathBar] and the
/// page's [search] on one row, the bar two thirds of it (as wide without
/// a search, so it keeps its place from page to page); in a narrow pane
/// the search under the bar; then a hairline over the page's sections.
class ScopeBar extends StatelessWidget {
  const new({
    required this.daemon,
    required this.folder,
    required this.onFolder,
    super.key,
    this.tabs,
    this.search,
  });

  final Daemon daemon;
  final String folder;
  final ValueChanged<String> onFolder;
  final Widget? tabs;
  final Widget? search;

  /// Below this width the search goes under the path bar.
  static const stackBelow = 560.0;

  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    final bar = PathBar(daemon, folder, onShow: onFolder);
    final search = this.search;
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (tabs case final tabs?) ...[tabs, const SizedBox(height: _gap)],
          if (box.maxWidth < stackBelow)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [bar, ?search],
            )
          else
            Row(
              children: [
                Expanded(flex: 2, child: bar),
                const SizedBox(width: _gap),
                Expanded(child: search ?? const SizedBox()),
              ],
            ),
          const SizedBox(height: 16),
          SizedBox(height: 1, child: ColoredBox(color: t.line)),
        ],
      ),
    );
  }
}
