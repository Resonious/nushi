import 'package:flutter/material.dart';

import 'package:nushi/cards.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/widgets.dart';

/// One question of a form: a field with options, or a text field, and the
/// free-text "Other" field the daemon pairs with it, if any.
typedef AskedQuestion = ({Field field, Field? other});

/// A form's [fields] as its questions, each "Other" field beside the one
/// it answers.
List<AskedQuestion> askedQuestions(List<Field> fields) {
  final out = <AskedQuestion>[];
  for (final f in fields) {
    if (f.otherFor.isNotEmpty && out.lastOrNull?.field.id == f.otherFor) {
      out.last = (field: out.last.field, other: f);
    } else {
      out.add((field: f, other: null));
    }
  }
  return out;
}

/// One of a question's options: its name and, under it, its description.
/// Waiting, it's a row on `lifted` led by its [digit] in a chip, as
/// Claude's card has it: [picked], the row takes the accent's soft fill
/// and its chip the accent, and the rows not picked stand back ([dimmed]),
/// as they do while the box's text is the answer; for [many] the chip is
/// a check box, a check on the accent once picked, and no row stands back. [at]: ↑/↓ are on it. Without [onTap] it's
/// an answered question's, read-only: a radio button or check box, no
/// digit, no row to press, its description beside its name, and its name
/// muted unless [picked]; [said] is what was typed for it (an "Other"
/// answer), after its name, and [note] the note on it, a line under it in
/// the secondary colour.
class QuestionOption extends StatelessWidget {
  const new(
    this.option, {
    required this.many,
    required this.picked,
    required this.onTap,
    super.key,
    this.digit,
    this.at = false,
    this.said = '',
    this.note = '',
    this.dimmed = false,
  });

  final Option option;
  final String? digit;
  final bool many;
  final bool picked;
  final bool at;
  final VoidCallback? onTap;
  final String said;
  final String note;
  final bool dimmed;

  /// How much of a [dimmed] option shows: plainly fainter, still more
  /// than a disabled control's 45%, since it can still be picked.
  static const dimmedOpacity = 0.55;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final readOnly = onTap == null;
    final touch = TouchTargets.of(context);
    final mark = Icon(
      switch ((many, picked)) {
        (false, false) => Icons.radio_button_unchecked,
        (false, true) => Icons.radio_button_checked,
        (true, false) => Icons.check_box_outline_blank,
        (true, true) => Icons.check_box,
      },
      size: 16,
      color: picked ? t.accentInk : t.textSecondary,
    );
    final name = TextSpan(
      text: option.name,
      style: theme.ui(readOnly && !picked ? t.textMuted : t.text),
      children: [
        if (said.isNotEmpty) TextSpan(text: '  $said', style: theme.ui(t.text)),
        if (readOnly && option.description.isNotEmpty)
          TextSpan(
            text: '  ${option.description}',
            style: theme.ui(t.textMuted, size: 12),
          ),
      ],
    );
    final words = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(name),
          if (!readOnly && option.description.isNotEmpty)
            Text(option.description, style: theme.ui(t.textMuted, size: 12)),
          // Under the option it's on, so it reads as the pick's.
          if (note.isNotEmpty)
            Text.rich(TextSpan(children: noteSpans(theme, note))),
        ],
      ),
    );
    // Read-only, nothing to press: no fill, no hand, no focus. A row may
    // wrap: its mark stays by its first line.
    if (readOnly) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: _markTop(context)),
              child: mark,
            ),
            words,
          ],
        ),
      );
    }
    final side = MediaQuery.textScalerOf(context).scale(20);
    final row = Row(
      spacing: 10,
      children: [
        // A phone has no keys: no digit, and a chip only as a check box.
        if (!touch || many)
          Container(
            width: side,
            height: side,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: picked ? t.accent : t.base,
              borderRadius: BorderRadius.circular(NushiTheme.tag),
            ),
            child: many && picked
                ? Icon(Icons.check, size: side * 0.7, color: t.onAccent)
                : digit == null || touch
                ? null
                : keyHint(
                    context,
                    digit!,
                    color: picked ? t.onAccent : t.textMuted,
                  ),
          ),
        words,
        // A phone's one pick has no chip to fill: a check ends its row,
        // its room kept so the words wrap the same picked or not.
        if (touch && !many)
          Visibility.maintain(
            visible: picked,
            child: Icon(Icons.check, size: 16, color: t.accentInk),
          ),
      ],
    );
    return Tap(
      onTap: onTap,
      selected: picked || at,
      // Several picks: each one's chip is its check, the row stays plain.
      fill: picked && !many
          ? t.accentSoft
          : at
          ? t.selected
          : t.lifted,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: dimmed ? Opacity(opacity: dimmedOpacity, child: row) : row,
    );
  }

  /// How far down a 16-point mark sits to centre on the first line.
  static double _markTop(BuildContext context) {
    final style = NushiTheme.of(context).ui(NushiTheme.of(context).t.text);
    return (MediaQuery.textScalerOf(context).scale(style.fontSize!) *
                style.height! -
            16) /
        2;
  }
}

/// An answered question's lines: its title, and each answer, or that it
/// was skipped or cancelled.
List<Widget> answeredLines(BuildContext context, Item item) => [
  CardTitle(item.text, waiting: false),
  ...answerSummary(context, item),
];

/// [note] labelled as the note on a pick: "Note:" muted, then the note in
/// the secondary colour, so it reads neither as one more answer nor as
/// the option's description.
List<InlineSpan> noteSpans(NushiTheme theme, String note, {double size = 13}) =>
    [
      TextSpan(
        text: 'Note: ',
        style: theme.ui(theme.t.textMuted, size: size),
      ),
      TextSpan(
        text: note,
        style: theme.ui(theme.t.textSecondary, size: size),
      ),
    ];

/// A line of a several-question card's review: the question's [title]
/// muted, then what was [said] for it, its note after it as on the
/// answered card, or "Not answered".
Widget reviewLine(
  NushiTheme theme,
  String title,
  ({String answer, String note}) said,
) {
  final t = theme.t;
  return Text.rich(
    TextSpan(
      text: '$title   ',
      style: theme.ui(t.textMuted, size: 12),
      children: [
        if (said case (:final answer, :final note)
            when answer.isNotEmpty || note.isNotEmpty) ...[
          TextSpan(text: answer, style: theme.ui(t.text, size: 12)),
          if (note.isNotEmpty) ...[
            const TextSpan(text: '  '),
            ...noteSpans(theme, note, size: 12),
          ],
        ] else
          TextSpan(text: 'Not answered', style: theme.ui(t.needs, size: 12)),
      ],
    ),
  );
}

/// The note on [q]'s pick, or '': its "Other" text where the agent read
/// it as one (Field.note) and an option was picked.
String answeredNote(AskedQuestion q) =>
    (q.other?.note ?? false) && q.field.values.isNotEmpty
    ? q.other!.values.join(', ')
    : '';

/// The lines under an answered question's title: each answer, or that it
/// was skipped or cancelled. A note on a pick follows it, in the
/// secondary colour, rather than standing as an answer of its own.
List<Widget> answerSummary(BuildContext context, Item item) {
  final theme = NushiTheme.of(context);
  final muted = theme.ui(theme.t.textMuted, size: 12);
  if (item.status != 'answered') {
    return [
      Text(item.status == 'declined' ? 'Skipped' : 'Cancelled', style: muted),
    ];
  }
  Widget line(Field f, String note) => Text.rich(
    TextSpan(
      text: '${f.options.isEmpty ? f.title : f.description}  ',
      style: muted,
      children: [
        TextSpan(
          text: f.values
              .map(
                (v) => f.options.where((o) => o.id == v).firstOrNull?.name ?? v,
              )
              .join(', '),
          style: theme.ui(theme.t.text, size: 12),
        ),
        if (note.isNotEmpty) ...[
          TextSpan(text: '  ', style: muted),
          ...noteSpans(theme, note, size: 12),
        ],
      ],
    ),
  );
  return [
    for (final q in askedQuestions(item.fields))
      if (answeredNote(q) case final note when note.isNotEmpty)
        line(q.field, note)
      else
        for (final f in [q.field, ?q.other])
          if (f.values.isNotEmpty) line(f, ''),
  ];
}
