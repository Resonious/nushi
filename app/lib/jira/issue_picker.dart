import 'dart:async';

import 'package:nushi/controls/picker.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/jira/jira_view_parts.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';

/// The New chat dialog's issue step: a field for an issue's link (pasted),
/// its key (on the site used last) or words of it, and the issues that
/// match on every site added (FindJiraIssues), for [onPick]. The arrows
/// move, Enter picks, Esc goes [onBack]. A link matching several sites
/// lists the issue on each, to pick from.
class IssuePicker extends StatefulWidget {
  const new({
    required this.daemon,
    required this.sites,
    required this.onPick,
    required this.onBack,
    this.text = '',
    super.key,
  });

  final Daemon daemon;

  /// The sites added: a row names its site when there are several.
  final List<JiraSite> sites;
  final ValueChanged<FoundJiraIssue> onPick;
  final VoidCallback onBack;

  /// What the field starts with (a link pasted into the dialog).
  final String text;

  @override
  State<IssuePicker> createState() => _IssuePickerState();
}

class _IssuePickerState extends State<IssuePicker> {
  late final _text = TextEditingController(text: widget.text);
  FindJiraIssuesResponse? _found;
  String? _error;
  int _at = 0;

  /// The lit row's, to keep it in view.
  final GlobalKey _lit = GlobalKey(debugLabel: 'lit issue');
  Timer? _wait;

  /// The text of the newest search, so an older answer is dropped.
  String? _asked;

  /// The text [_found] answers; null after a search failed. ⏎ picks only
  /// from the answer to what the field says.
  String? _answered;

  @override
  void initState() {
    super.initState();
    _text.addListener(_typed);
    unawaited(_find());
  }

  @override
  void dispose() {
    _wait?.cancel();
    _text.dispose();
    super.dispose();
  }

  String _last = '';

  void _typed() {
    if (_text.text == _last) return; // the caret moved
    _last = _text.text;
    _wait?.cancel();
    _wait = Timer(Waits.typing, () => unawaited(_find()));
  }

  Future<void> _find() async {
    final text = _asked = _text.text.trim();
    try {
      final r = await widget.daemon.client.findJiraIssues(
        FindJiraIssuesRequest(text: text, site: lastJiraSite.value ?? ''),
      );
      if (!mounted || text != _asked) return;
      setState(() {
        _found = r;
        _answered = text;
        _error = null;
        _at = 0;
      });
    } on Object catch (e) {
      if (!mounted || text != _asked) return;
      setState(() {
        _answered = null;
        _error = errorText(e);
      });
    }
  }

  List<FoundJiraIssue> get _issues => _found?.issues ?? const [];

  void _pick(int i) {
    final f = _issues[i];
    lastJiraSite.value = f.site;
    widget.onPick(f);
  }

  /// ↑↓ move the lit row, kept in view (its rows are two lines and grow
  /// with the text, so it's found by its key, not its index); ⏎ picks it
  /// once what's typed is answered; Esc goes back.
  KeyEventResult _key(FocusNode _, KeyEvent e) => pickKey(
    e,
    count: _issues.length,
    at: _at,
    move: (to, by) {
      setState(() => _at = to);
      revealRow(_lit, down: by > 0);
    },
    pick: _answered == _text.text.trim() ? () => _pick(_at) : null,
    escape: widget.onBack,
  );

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final found = _found;
    final unknown = found?.unknownSite ?? '';
    final note = switch (()) {
      _ when _error != null => _error,
      _ when found == null => 'Looking…',
      _ when unknown.isNotEmpty => null,
      _ when found.issues.isEmpty =>
        _asked!.isEmpty ? 'No issues looked at lately' : 'No issues match',
      _ => null,
    };
    final sites = {for (final f in _issues) f.site};
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 8, 6),
          child: Row(
            children: [
              IconTap(Icons.arrow_back, tooltip: 'Back', onTap: widget.onBack),
              const SizedBox(width: 4),
              Text(
                'Jira issue',
                style: theme.ui(t.text, weight: FontWeight.w600),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
          child: Focus(
            onKeyEvent: _key,
            child: TextField(
              controller: _text,
              autofocus: true,
              style: theme.ui(t.text),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'A link, a key, or words',
              ),
            ),
          ),
        ),
        if (unknown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: Wrap(
              children: [
                Text(
                  "${Uri.tryParse(unknown)?.host ?? unknown} isn't added. ",
                  style: theme.ui(t.textMuted, size: 12),
                ),
                LinkText(
                  'Settings › Jira',
                  size: 12,
                  // Out of the New chat dialog, to Settings over the window.
                  onTap: () {
                    Navigator.popUntil(context, (r) => r.isFirst);
                    widget.daemon.openSettings(section: SettingsSection.jira);
                  },
                ),
              ],
            ),
          )
        else if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: Text(note, style: theme.ui(t.textMuted, size: 12)),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final (i, f) in _issues.indexed)
                  _row(
                    theme,
                    i,
                    f,
                    site: widget.sites.length > 1 || sites.length > 1,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _row(NushiTheme theme, int i, FoundJiraIssue f, {required bool site}) {
    final t = theme.t;
    final is_ = f.issue;
    return Tap(
      key: i == _at ? _lit : null,
      onTap: () => _pick(i),
      selected: i == _at,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(is_.key, style: theme.code(t.textSecondary, size: 11.5)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  site ? f.site : '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.ui(t.textMuted, size: 11.5),
                ),
              ),
              Text(
                is_.status,
                style: theme.ui(statusColor(t, is_.statusCategory), size: 11.5),
              ),
            ],
          ),
          Text(
            is_.summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.ui(t.text),
          ),
        ],
      ),
    );
  }
}
