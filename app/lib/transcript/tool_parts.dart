/// A tool row's parts: its title, its body's input and output, and its
/// Preview button.
library;

import 'dart:convert';

import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/browser/browser_address.dart' show isWebPage;
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/preview/preview.dart';
import 'package:nushi/preview/preview_entry.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/fold_marks.dart';
import 'package:nushi/web/web_page.dart' show openInBrowserOrSay;
import 'package:nushi/web/web_views.dart' show webEmbedded;

/// The MCP server and tool [it] calls, or asks to, as the daemon's harness
/// read them from the agent's own naming (`Item.mcp_server`, `mcp_tool`);
/// null for any other call. A daemon below API 140 sends neither, and its
/// MCP calls show as any other call (ADR 0068's amendment).
(String, String)? mcpOf(Item it) => it.mcpServer.isEmpty || it.mcpTool.isEmpty
    ? null
    : (it.mcpServer, it.mcpTool);

/// The MCP server of Nushi's own tools (the daemon's `chats.ToolsServer`).
const nushiServer = 'nushi';

/// The input a call shows: an MCP call's arguments alone when its input
/// wraps them with the call's own server and tool (Codex's `{server, tool,
/// arguments}`), which its title already says, so every agent's reads the
/// same; else the input as the daemon keeps it (one cut short too).
String shownInput(Item it) => _shownInputs[it] ??= _unwrapped(it);

final _shownInputs = Expando<String>();

String _unwrapped(Item it) {
  final mcp = mcpOf(it);
  if (mcp == null || !it.input.startsWith('{')) return it.input;
  try {
    final input = jsonDecode(it.input);
    return switch (input) {
      {
        'server': final String server,
        'tool': final String tool,
        'arguments': final Object args,
      }
          when (server, tool) == mcp && input.length == 3 =>
        const JsonEncoder.withIndent('  ').convert(args),
      _ => it.input,
    };
  } on FormatException {
    return it.input;
  }
}

/// Whether [it] is a call to Nushi's show tool (ADR 0068), or the ask to
/// run one; the daemon's `isShow` goes by the same.
bool isShow(Item it) => it.mcpServer == nushiServer && it.mcpTool == 'show';

/// The file a show call names, from its input: `path`, inside `arguments`
/// on Codex. Null while its input hasn't come (Claude's comes just after
/// the call), or when it was cut short.
String? showPath(Item it) => isShow(it) ? _argument(it, 'path') : null;

/// The page a show call names (ADR 0100), as [showPath] its file: `url`.
/// The daemon refused any but a page on this Mac's loopback.
String? showUrl(Item it) => isShow(it) ? _argument(it, 'url') : null;

/// A string argument of a call to one of Nushi's tools, from its input
/// (inside `arguments` on Codex), its unprintable characters marked; null
/// when it hasn't come, was cut short, or is empty.
String? _argument(Item it, String key) {
  if (it.input.isEmpty) return null;
  try {
    final input = jsonDecode(it.input);
    final args = input is Map ? input['arguments'] ?? input : null;
    final value = args is Map ? args[key] : null;
    return value is String && value.isNotEmpty ? plainPath(value) : null;
  } on FormatException {
    return null;
  }
}

/// What the rows and cards of Nushi's dev server tools (ADR 0100) say,
/// by tool: done, doing, and asked to do or failed. Each but the list's is
/// followed by the entry's name.
const serverVerbs = {
  'preview_list': ('Listed servers', 'Listing servers', 'List servers'),
  'preview_start': ('Started', 'Starting', 'Start'),
  'preview_stop': ('Stopped', 'Stopping', 'Stop'),
  'preview_logs': (
    'Read the logs of',
    'Reading the logs of',
    'Read the logs of',
  ),
};

/// Which of Nushi's dev server tools [it] calls, or asks to ('preview_start');
/// null for any other.
String? serverTool(Item it) =>
    it.mcpServer == nushiServer && serverVerbs.containsKey(it.mcpTool)
    ? it.mcpTool
    : null;

/// What a call to a dev server tool did, does or failed to do, by its
/// status ([serverVerbs]); null for another call.
String? serverVerb(Item it) => switch (serverVerbs[serverTool(it)]) {
  null => null,
  (final did, final doing, final tried) => switch (it.status) {
    'failed' => tried,
    'pending' || 'in_progress' => doing,
    _ => did,
  },
};

/// A dev server tool's result to show as written, never as Markdown (a
/// server's lines would run together, `__init__` turn bold): its text, or
/// what's inside the fence claude-acp-go puts around a failure's.
String serverOutput(String text) {
  final whole = _wholeFence.firstMatch(text.trim());
  return whole == null ? text : whole[2]!;
}

final _wholeFence = RegExp(r'^(`{3,})[^`\n]*\n([\s\S]*?)\n\1$');

/// The entry a call to a dev server tool names: its `name`.
String? serverName(Item it) =>
    serverTool(it) == null ? null : _argument(it, 'name');

final _unprintable = RegExp(
  '[\x00-\x1f\x7f\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]',
);

/// [path], an agent's, with what could make it read as something else
/// (new lines, bidi controls) marked. It only names the file: the daemon
/// checks whatever the app asks for.
String plainPath(String path) => path.replaceAll(_unprintable, '�');

/// A tool call's title: the agent's, but an MCP call reads as its tool,
/// then its server in parentheses, "search_issues (github)"; a gateway's
/// as the tool its input names (`tool`, `tool_name` or `name`) in its own
/// tool's place, "jira_search (example-mcp-gateway)", its own in the raw
/// name on hover. Never "github, search_issues", a list of two (issue
/// 119).
String toolTitle(Item it) {
  if (isShow(it)) return 'Showing a file';
  if (serverVerb(it) case final verb?) {
    // A name yet to come (or the list's, which names none).
    return serverTool(it) == 'preview_list' ? verb : '$verb a server';
  }
  final mcp = mcpOf(it);
  if (mcp == null) return it.title;
  final (server, tool) = mcp;
  final inner = innerTool(shownInput(it), own: tool);
  return '${inner ?? tool} ($server)';
}

final _innerKey = RegExp(
  r'^  "(tool|tool_name|name)": ("(?:[^"\\]|\\.)*")',
  multiLine: true,
);

final _argsKey = RegExp(
  '^  "(arguments|args|params|parameters)": ',
  multiLine: true,
);

/// The tool an input names at its top level (`tool`, then `tool_name`, each
/// a string; `name` only beside the call's `arguments`, as a gateway's, so
/// that a tool's own `name` argument isn't taken for one), read from the
/// indented JSON the daemon keeps, which may be cut short. A name that is
/// the call's [own] tool isn't another: an input that wraps the call's
/// arguments names its own tool so (Codex's `{server, tool, arguments}`).
String? innerTool(String input, {String? own}) {
  final found = {for (final m in _innerKey.allMatches(input)) m[1]!: m[2]!};
  final keys = ['tool', 'tool_name', if (_argsKey.hasMatch(input)) 'name'];
  for (final key in keys) {
    final quoted = found[key];
    if (quoted == null) continue;
    try {
      final name = (jsonDecode(quoted) as String).trim();
      if (name.isNotEmpty && name != own) return name;
    } on FormatException {
      continue;
    }
  }
  return null;
}

/// Whether a call runs a command: its title is the command.
bool isCommand(Item it) =>
    it.toolKind == 'execute' &&
    it.title.isNotEmpty &&
    !isShow(it) &&
    serverTool(it) == null;

/// Whether a call's input shows: it has one and no diff or command says
/// what it did, and either nothing else shows or it's a tool ACP has no kind
/// for (an MCP tool's), whose content is only its result. A show call's
/// title says its input, as a dev server tool's does. The daemon's find
/// counts with a Go copy of this, [showsRawOutput] and [isCommand]
/// (internal/features/chats/text_find.go's findText): change both.
bool showsInput(Item it) =>
    it.input.isNotEmpty &&
    !isShow(it) &&
    serverTool(it) == null &&
    it.diffs.isEmpty &&
    !isCommand(it) &&
    (it.text.trim().isEmpty || it.toolKind == 'other' || it.toolKind.isEmpty);

/// Whether a call's raw output shows: the agent's content showed nothing.
/// Copied in the daemon's findText, as [showsInput] says.
bool showsRawOutput(Item it) =>
    it.rawOutput.isNotEmpty &&
    it.text.trim().isEmpty &&
    it.diffs.isEmpty &&
    !isCommand(it);

/// Whether a call has anything to show when opened.
bool hasToolBody(Item it) =>
    it.text.trim().isNotEmpty ||
    it.diffs.isNotEmpty ||
    isCommand(it) ||
    showsInput(it) ||
    showsRawOutput(it);

/// A labelled part of a tool call's body ("Input", "Output").
class ToolSection extends StatelessWidget {
  const new(this.label, this.child, {super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Text(label, style: theme.ui(theme.t.textMuted, size: 11.5)),
        child,
      ],
    );
  }
}

/// Raw text from the agent (a call's input or output), in code type,
/// folded to [folded] lines ([FoldedText]); it sits on the code surface of
/// its call's open row.
class RawText extends StatelessWidget {
  const new(this.text, {super.key, this.folded = 4});

  final String text;
  final int folded;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return Marks(
      child: FoldedText(
        text,
        style: theme.code(t.text, size: 12).copyWith(height: 1.35),
        folded: folded,
        padding: const EdgeInsets.only(top: 2),
      ),
    );
  }
}

/// [text] folded to [folded] lines, with "Show all" under it when it's
/// longer, and "Show less" once it's open; [padding] is the link's.
class FoldedText extends StatefulWidget {
  const new(
    this.text, {
    required this.style,
    required this.folded,
    required this.padding,
    super.key,
  });

  final String text;
  final TextStyle style;
  final int folded;
  final EdgeInsets padding;

  @override
  State<FoldedText> createState() => _FoldedTextState();
}

class _FoldedTextState extends State<FoldedText> implements FoldControl {
  bool _open = false;

  @override
  bool get open => _open;

  @override
  set open(bool value) => setState(() => _open = value);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: widget.style),
        maxLines: widget.folded,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: box.maxWidth);
      final folds = painter.didExceedMaxLines;
      painter.dispose();
      final column = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.text,
            style: widget.style,
            maxLines: _open || !folds ? null : widget.folded,
            overflow: _open || !folds ? null : TextOverflow.fade,
          ),
          if (folds)
            Padding(
              padding: widget.padding,
              child: LinkText(
                _open ? 'Show less' : 'Show all',
                size: 12,
                onTap: () => setState(() => _open = !_open),
              ),
            ),
        ],
      );
      // Short enough to show whole, it isn't a fold.
      return FoldMark(this, cuts: true, active: folds, child: column);
    },
  );
}

/// A tool row's Preview, a small pill: opens [path]'s preview, marked
/// while it's the one open. None without [Previews] above to open it.
class PreviewButton extends StatelessWidget {
  const new(this.path, {super.key});

  final String path;

  @override
  Widget build(BuildContext context) {
    final previews = Previews.of(context);
    final open = previews?.open;
    if (open == null) return const SizedBox.shrink();
    Widget pill({required bool on}) => PillButton(
      label: 'Preview',
      icon: Icons.visibility_outlined,
      tooltip: 'Preview ${baseName(path)}',
      onPressed: () => open(path),
      small: true,
      on: on,
    );
    final current = previews?.current;
    final name = previews?.name ?? (p) => p;
    return current == null
        ? pill(on: false)
        : ValueListenableBuilder(
            valueListenable: current,
            builder: (context, v, _) =>
                pill(on: v is PreviewFile && name(v.path) == name(path)),
          );
  }
}

/// A show call's Open (ADR 0100): opens [url], a page on this Mac, in a
/// browser tab beside the chat, or without the app's own web views (Linux,
/// ADR 0104) in the default browser, as the user's click asks. None without
/// [Previews.browse] (the phone, whose loopback isn't the Mac's), nor for
/// what a tab wouldn't show (`isWebPage`: a file, a user name), whichever
/// opens it: [url] is the agent's own argument, not the daemon's checked
/// address.
class OpenPageButton extends StatelessWidget {
  const new(this.url, {super.key});

  final String url;

  @override
  Widget build(BuildContext context) {
    final browse = Previews.of(context)?.browse;
    final at = Uri.tryParse(url);
    if (browse == null || at == null || !isWebPage(at)) {
      return const SizedBox.shrink();
    }
    return PillButton(
      label: 'Open',
      icon: Icons.open_in_browser,
      tooltip: 'Open $url',
      small: true,
      onPressed: () {
        if (!webEmbedded) return openInBrowserOrSay(context, at);
        browse(at);
        return null;
      },
    );
  }
}
