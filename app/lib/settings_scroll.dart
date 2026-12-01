import 'dart:math';

import 'package:flutter/material.dart';

/// A Settings page's scroll: [builder] told whether the page's list has
/// scrolled from its top, and given `room`, the sliver that ends the
/// list and keeps the room a fold leaves at its end
/// ([SettingsScroll.hold]).
class SettingsScroll extends StatefulWidget {
  const new({required this.builder, super.key});

  final Widget Function(
    BuildContext context, {
    required bool scrolled,
    required Widget room,
  })
  builder;

  /// Holds the page around [context] where it stands on screen before
  /// something on it folds under the pointer (an MCP agent's header), so
  /// what was pressed stays put (the owner's rule): scrolled to its end,
  /// the page would get shorter and the scroll would pull what's left
  /// down under the pointer. The room the fold leaves at the end stays,
  /// blank, until the page is scrolled up into what's left or what's on
  /// it grows into the room again.
  static void hold(BuildContext context) {
    final page = context.findAncestorStateOfType<_SettingsScrollState>();
    final p = Scrollable.maybeOf(context)?.position;
    if (page == null || p == null || !p.hasContentDimensions) return;
    // A page that fits doesn't scroll, so nothing moves.
    if (p.maxScrollExtent <= p.minScrollExtent) return;
    page._end.value = p.pixels + p.viewportDimension;
  }

  @override
  State<SettingsScroll> createState() => _SettingsScrollState();
}

class _SettingsScrollState extends State<SettingsScroll> {
  bool _scrolled = false;

  /// Where the page's list must reach at least, from its top: the
  /// bottom of what showed as a fold began; null when nothing is held.
  final _end = ValueNotifier<double?>(null);

  void _at(ScrollMetrics m) {
    if (m.axis != Axis.vertical) return;
    final scrolled = m.pixels > m.minScrollExtent;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    // Scrolled up, the room under what shows goes, so the page can't be
    // scrolled down into blank room.
    final shown = m.pixels + m.viewportDimension;
    if (_end.value case final end? when shown < end) _end.value = shown;
  }

  @override
  void dispose() {
    _end.dispose();
    super.dispose();
  }

  // A scroll, and the list's own size changing (a search shortening it
  // puts it back at its top without a scroll).
  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0) _at(n.metrics);
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.depth == 0) _at(n.metrics);
            return false;
          },
          child: widget.builder(
            context,
            scrolled: _scrolled,
            room: _Room(_end),
          ),
        ),
      );
}

/// The list's last sliver: as high as the list needs to still reach the
/// end held, nothing while none is; once what's on the page reaches the
/// end itself, it holds nothing more.
class _Room extends StatelessWidget {
  const new(this.end);

  final ValueNotifier<double?> end;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: end,
    builder: (context, end, _) => end == null
        ? const SliverToBoxAdapter()
        : SliverLayoutBuilder(
            builder: (context, c) {
              final room = end - c.precedingScrollExtent;
              // Past it (not at it, as when the hold is taken).
              if (room < -0.5) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (this.end.value == end) this.end.value = null;
                });
              }
              return SliverToBoxAdapter(child: SizedBox(height: max(0, room)));
            },
          ),
  );
}
