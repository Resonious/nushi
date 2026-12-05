import 'dart:math';

import 'package:nushi/controls/kept_scrolls.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings_scroll.dart';
import 'package:nushi/theme/theme.dart';

// Settings' parts, as macOS System Settings lays them out: a section's
// title, then rounded groups of rows, each row its label (and a muted
// line under it) on the left and its control on the right, at the
// group's edge.

/// A section of Settings: [title] (with [actions] at the end of its line)
/// and [children], then any [slivers] (a long list built lazily), in a
/// column at most [maxWidth] wide, [gutter] from the nav (left-aligned:
/// centered, a wide window put the content far from the nav it belongs
/// to); [bottom] stays under it all, outside the scroll. A [head] (a
/// search field) goes under the title, and the two then stay in view
/// while the rest scrolls.
class SettingsPage extends StatelessWidget {
  const new({
    required this.title,
    super.key,
    this.actions = const [],
    this.children = const [],
    this.slivers = const [],
    this.head,
    this.bottom,
  });

  /// The content's widest.
  static const maxWidth = 740.0;

  /// How far the modal's Close sits in from the page's top right corner.
  static const closeInset = 12.0;

  /// The room the modal's Close takes from the page's right edge: its
  /// inset, its 26-point box and a 12-point gap before the title's
  /// actions, so they never crowd it.
  static const double closeRoom = closeInset + 26 + 12;

  /// The space between the nav and the content, and at least this on the
  /// right.
  static const gutter = 32.0;

  final String title;
  final List<Widget> actions;
  final List<Widget> children;
  final List<Widget> slivers;
  final Widget? head;
  final Widget? bottom;

  /// The right padding that keeps the column at most [maxWidth] wide in
  /// [width].
  static double right(double width) => max(gutter, width - gutter - maxWidth);

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return SettingsScroll(
      builder: (context, {required scrolled, required room}) => LayoutBuilder(
        builder: (context, box) {
          final pad = EdgeInsets.only(left: gutter, right: right(box.maxWidth));
          final name = Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.ui(t.text, size: 20, weight: FontWeight.w600),
          );
          // Narrow, the actions go under the title rather than cut it.
          final narrow =
              box.maxWidth - gutter - right(box.maxWidth) < 520 &&
              actions.isNotEmpty;
          // The title's line stays clear of Close in the corner.
          final heading = Padding(
            padding: EdgeInsets.only(
              bottom: 18,
              right: max(0, closeRoom - right(box.maxWidth)),
            ),
            child: narrow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      SizedBox(height: 30, child: name),
                      Row(spacing: 8, children: actions),
                    ],
                  )
                : SizedBox(
                    height: 30,
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(child: name),
                        ...actions,
                      ],
                    ),
                  ),
          );
          // A hairline under it once the list has scrolled under it, so the
          // cut reads as an edge (as macOS draws it); its room kept before.
          final pinned = head == null
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: pad.copyWith(top: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [heading, head!],
                      ),
                    ),
                    SizedBox(
                      key: const ValueKey('settings-head-edge'),
                      height: 1,
                      child: scrolled ? ColoredBox(color: t.line) : null,
                    ),
                  ],
                );
          // Its own traversal group: Tab goes through the page in order,
          // not to the nav beside it and back by where each stop sits.
          return FocusTraversalGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?pinned,
                Expanded(
                  child: keptScroll(
                    'settings $title', // kept across launches
                    CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: pad.copyWith(top: pinned == null ? 18 : 0),
                          sliver: SliverList.list(
                            children: [
                              if (pinned == null) heading,
                              ...children,
                            ],
                          ),
                        ),
                        for (final s in slivers)
                          SliverPadding(padding: pad, sliver: s),
                        const SliverToBoxAdapter(child: SizedBox(height: 28)),
                        room,
                      ],
                    ),
                  ),
                ),
                if (bottom case final b?) Padding(padding: pad, child: b),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A group of rows in a card, an optional [title] over it (with [actions]
/// at the end of its line, and [about], what the group holds, under it)
/// and a [footer] under it; a hairline between rows, and [empty] ("None")
/// in the box without any.
class SettingsGroup extends StatelessWidget {
  const new({
    required this.children,
    super.key,
    this.title,
    this.about,
    this.footer,
    this.empty,
    this.actions = const [],
  });

  final String? title;
  final List<Widget> actions;
  final String? about;
  final Widget? footer;
  final String? empty;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final muted = theme.ui(t.textMuted, size: 12);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null || about != null)
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title case final title?)
                    SizedBox(
                      height: actions.isEmpty ? null : 30,
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: theme.ui(
                                t.textSecondary,
                                size: 12,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                          ...actions,
                        ],
                      ),
                    ),
                  if (about case final about?) Text(about, style: muted),
                ],
              ),
            ),
          // A card on the modal's pane (ADR 0111): its fill and corners, no
          // outline, its rows cut to the corners (a row's hover fill).
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: cardBox(t),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (children.isEmpty && empty != null)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(empty!, style: muted),
                  ),
                for (final (i, c) in children.indexed) ...[
                  if (i > 0) Container(height: 1, color: t.line),
                  c,
                ],
              ],
            ),
          ),
          if (footer case final f?)
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 7),
              child: DefaultTextStyle(style: muted, child: f),
            ),
        ],
      ),
    );
  }
}

/// A row's height at least.
const settingsRowHeight = 46.0;

/// A row of a [SettingsGroup]: [label] and its [description] on the left
/// (cut to [descriptionLines] when given: text that isn't Nushi's own, as
/// a reply card's words), then [note], [control] on the right, at the
/// group's edge.
class SettingsRow extends StatelessWidget {
  const new(
    this.label, {
    super.key,
    this.description,
    this.control,
    this.descriptionColor,
    this.descriptionLines,
    this.note,
    this.stackBelow,
  });

  final String label;
  final String? description;
  final Widget? control;
  final Color? descriptionColor;
  final int? descriptionLines;

  /// A muted line of its own under [description], what holds whatever it
  /// says (Remote access's "Keeps the Mac awake" under its state, which
  /// can be an error): never joined onto the description with a comma.
  final String? note;

  /// The row's width under which [control] goes under the label, at its
  /// left, rather than squeeze the label beside a wide control (a field,
  /// two buttons); null keeps it beside at any width.
  final double? stackBelow;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.ui(t.text)),
        if (description case final d? when d.isNotEmpty)
          Text(
            d,
            maxLines: descriptionLines,
            overflow: descriptionLines == null ? null : TextOverflow.ellipsis,
            style: theme.ui(descriptionColor ?? t.textMuted, size: 12),
          ),
        if (note case final n? when n.isNotEmpty)
          Text(n, style: theme.ui(t.textMuted, size: 12)),
      ],
    );
    Widget beside() => Row(
      children: [
        Expanded(child: words),
        if (control case final c?) ...[const SizedBox(width: 16), c],
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: settingsRowHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: switch ((stackBelow, control)) {
          (final below?, final c?) => LayoutBuilder(
            builder: (context, box) => box.maxWidth >= below
                ? beside()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      words,
                      Align(alignment: Alignment.centerLeft, child: c),
                    ],
                  ),
          ),
          _ => beside(),
        },
      ),
    );
  }
}

/// A [SettingsRow] whose [SettingsSwitch] shows [pref] and sets it.
class PrefSwitchRow extends StatelessWidget {
  const new(this.label, this.pref, {super.key, this.description});

  final String label;
  final ValueNotifier<bool> pref;
  final String? description;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: pref,
    builder: (context, on, _) => SettingsRow(
      label,
      description: description,
      control: SettingsSwitch(value: on, onChanged: (v) => pref.value = v),
    ),
  );
}

/// A switch ([Toggle]), Settings' everywhere. [onChanged] takes a change; or
/// [run] makes it as a call, the switch off while it runs (a double click
/// sends once) and its error shown, as a [RunButton]. Off with neither.
class SettingsSwitch extends StatefulWidget {
  const new({required this.value, super.key, this.onChanged, this.run});

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Future<void> Function({required bool on})? run;

  @override
  State<SettingsSwitch> createState() => _SettingsSwitchState();
}

class _SettingsSwitchState extends State<SettingsSwitch> {
  final _runner = Runner();

  @override
  void dispose() {
    _runner.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _runner,
    builder: (context, running, _) => Toggle(
      value: widget.value,
      onChanged: switch (widget.run) {
        null => widget.onChanged,
        _ when running => null,
        final run => (on) => _runner.run(context, () => run(on: on)),
      },
    ),
  );
}
