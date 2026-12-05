import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:nushi/agents/mcp/mcp_servers.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/theme/theme.dart';

// What an MCP agent's header says of its servers at its end (McpAgent):
// the count and the problems, giving way on a narrow line.

/// What an agent's header says of its servers: how many it lists, how
/// many failed to connect, need a login or wait for approval, how many
/// wait on a folder not trusted, and whether the list or its check
/// failed.
@immutable
class McpSummary {
  const new({
    required this.count,
    this.failed = 0,
    this.needsLogin = 0,
    this.waiting = 0,
    this.untrusted = 0,
    this.error = false,
  });

  final int count;
  final int failed;
  final int needsLogin;

  /// Servers waiting for approval: a project's, neither approved nor
  /// rejected yet.
  final int waiting;

  /// Servers not loaded until the agent trusts the folder: PiG's in a
  /// folder it doesn't trust, Claude's approved in one it doesn't.
  final int untrusted;
  final bool error;

  /// [list]'s summary; null until its servers' states are known (before
  /// the list is read, and while a check runs on servers it hasn't said
  /// of yet), since a count then could be wrong: the plugins' servers and
  /// claude.ai's connectors come only with the check.
  static McpSummary? of(McpServers list) {
    if (!list.loaded) return null;
    final servers = list.servers;
    if (list.checking && servers.any((s) => s.state.isEmpty)) return null;
    bool used(McpServer s) => !s.untrusted && !s.off;
    int counted(bool Function(McpServer) what) =>
        servers.where((s) => used(s) && what(s)).length;
    return McpSummary(
      count: servers.length,
      failed: counted((s) => s.state == 'failed'),
      needsLogin: counted((s) => s.state == 'needs_auth'),
      waiting: counted((s) => s.state == 'pending' && !s.approved),
      // As each row says it (stateOf): not trusted wins over off.
      untrusted:
          servers.where((s) => s.untrusted).length +
          counted((s) => s.state == 'pending' && s.approved),
      error: list.error.isNotEmpty,
    );
  }

  /// The count in words: "None" for no servers (unless the list failed,
  /// when there's nothing to count), else "1 server", "3 servers".
  String? get countWords => switch (count) {
    0 when error => null,
    0 => 'None',
    1 => '1 server',
    _ => '$count servers',
  };

  /// The problems, each in words and its state's tone, most urgent first:
  /// what failed, then what waits on you, from what a click here unblocks
  /// (a login, then an approval) to the folder's trust, given in the agent
  /// itself. The folder is one, so its pill has no count, and says what
  /// each of its rows says.
  List<(String, NoteTone)> get problems => [
    if (error) ('Couldn’t check', NoteTone.crashed),
    if (failed > 0) ('$failed failed', NoteTone.crashed),
    if (needsLogin > 0)
      (
        needsLogin == 1 ? '1 needs login' : '$needsLogin need login',
        NoteTone.needs,
      ),
    if (waiting > 0) ('$waiting waiting for approval', NoteTone.needs),
    if (untrusted > 0) ('Folder not trusted', NoteTone.needs),
  ];

  @override
  bool operator ==(Object other) =>
      other is McpSummary &&
      other.count == count &&
      other.failed == failed &&
      other.needsLogin == needsLogin &&
      other.waiting == waiting &&
      other.untrusted == untrusted &&
      other.error == error;

  @override
  int get hashCode =>
      Object.hash(count, failed, needsLogin, waiting, untrusted, error);
}

/// A summary at a header's end: its count, muted, then each problem as a
/// pill in its state's ink. Where they don't all fit on the line, the
/// count gives way first, then the problems from the last, into one pill
/// saying how many more ("2 more", in the tone of the first it holds, its
/// tooltip naming them), so no problem goes unseen.
class McpSummaryRow extends StatelessWidget {
  const new(this.summary, {super.key});

  final McpSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final problems = summary.problems;
    final n = problems.length;
    return _GiveWay(
      count: summary.countWords != null,
      problems: n,
      children: [
        if (summary.countWords case final words?)
          Text(
            words,
            maxLines: 1,
            style: theme.ui(theme.t.textMuted, size: 12),
          ),
        for (final (words, tone) in problems) NotePill(words, tone: tone),
        for (var k = 1; k <= n; k++)
          NotePill(
            '$k more',
            tone: problems[n - k].$2,
            tip: [for (final (words, _) in problems.skip(n - k)) words]
                .join(', '),
          ),
      ],
    );
  }
}

/// [McpSummaryRow]'s line: its children are the count (with [count]), then
/// [problems] pills, then as many pills of how many more, the k-th
/// standing for the last k problems. It shows the first of these that
/// fits its width: all; the problems alone; the first problems and one
/// pill for the rest, fewer problems at a time; else the narrowest.
class _GiveWay extends MultiChildRenderObjectWidget {
  const new({
    required this.count,
    required this.problems,
    required super.children,
  });

  final bool count;
  final int problems;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGiveWay(count: count, problems: problems);

  @override
  void updateRenderObject(BuildContext context, _RenderGiveWay renderObject) =>
      renderObject
        ..count = count
        ..problems = problems;
}

class _GiveWayData extends ContainerBoxParentData<RenderBox>;

class _RenderGiveWay extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GiveWayData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GiveWayData> {
  new({required this._count, required this._problems});

  /// The room between two of its parts.
  static const gap = 8.0;

  bool _count;
  bool get count => _count;
  set count(bool v) {
    if (v == _count) return;
    _count = v;
    markNeedsLayout();
  }

  int _problems;
  int get problems => _problems;
  set problems(int v) {
    if (v == _problems) return;
    _problems = v;
    markNeedsLayout();
  }

  /// The children shown, at the last layout.
  List<RenderBox> _shown = [];

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GiveWayData) child.parentData = _GiveWayData();
  }

  /// The ways it can be shown, widest first.
  List<List<RenderBox>> get _ways {
    final all = getChildrenAsList();
    final lead = _count ? [all.first] : <RenderBox>[];
    final items = all.skip(lead.length).take(_problems).toList();
    final more = all.skip(lead.length + _problems).toList();
    return [
      [...lead, ...items],
      if (lead.isNotEmpty) items,
      for (var k = 1; k <= _problems; k++)
        [...items.take(_problems - k), more[k - 1]],
    ];
  }

  double _width(List<RenderBox> way, double height) =>
      way.fold(0.0, (w, r) => w + r.getMaxIntrinsicWidth(height)) +
      gap * max(0, way.length - 1);

  @override
  double computeMinIntrinsicWidth(double height) =>
      _ways.isEmpty ? 0 : _ways.map((w) => _width(w, height)).reduce(min);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _ways.isEmpty ? 0 : _width(_ways.first, height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      _tallest((r) => r.getMinIntrinsicHeight(double.infinity));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _tallest((r) => r.getMaxIntrinsicHeight(double.infinity));

  double _tallest(double Function(RenderBox) height) =>
      getChildrenAsList().map(height).fold(0.0, max);

  /// The way that fits [c], and its size.
  (List<RenderBox>, Size) _fit(
    BoxConstraints c,
    Size Function(RenderBox, BoxConstraints) size,
  ) {
    final loose = BoxConstraints(maxHeight: c.maxHeight);
    final ways = _ways;
    if (ways.isEmpty) return (const [], c.smallest);
    final sizes = {for (final r in getChildrenAsList()) r: size(r, loose)};
    double wide(List<RenderBox> way) =>
        way.fold(0.0, (w, r) => w + sizes[r]!.width) +
        gap * max(0, way.length - 1);
    final way = ways.firstWhere(
      (w) => wide(w) <= c.maxWidth,
      orElse: () => ways.last,
    );
    final height = way.fold(0.0, (h, r) => max(h, sizes[r]!.height));
    return (way, c.constrain(Size(wide(way), height)));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _fit(constraints, (r, c) => r.getDryLayout(c)).$2;

  @override
  void performLayout() {
    final (way, all) = _fit(constraints, (r, c) {
      r.layout(c, parentUsesSize: true);
      return r.size;
    });
    size = all;
    _shown = way;
    var x = 0.0;
    for (final r in way) {
      (r.parentData! as _GiveWayData).offset = Offset(
        x,
        (all.height - r.size.height) / 2,
      );
      x += r.size.width + gap;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final r in _shown) {
      context.paintChild(r, offset + (r.parentData! as _GiveWayData).offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final r in _shown.reversed) {
      final at = (r.parentData! as _GiveWayData).offset;
      final hit = result.addWithPaintOffset(
        offset: at,
        position: position,
        hitTest: (result, p) => r.hitTest(result, position: p),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _shown.forEach(visitor);
}
