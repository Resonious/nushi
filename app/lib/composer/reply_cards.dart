import 'package:nushi/composer/replies.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/images/images.dart';
import 'package:nushi/spelling/spell_check.dart';
import 'package:nushi/spelling/spell_field.dart';
import 'package:nushi/theme/theme.dart';

/// The replies waiting in the composer, as small cards, numbered when
/// there are two or more ([ReplyNumber]): a click opens one to edit its
/// text, and hovering one shows a button that removes it. [onDone] runs
/// when the editing ends (the composer takes the focus back).
class ReplyCards extends StatelessWidget {
  const new(this.replies, {required this.onDone, super.key});

  final Replies replies;
  final VoidCallback onDone;

  Future<void> _edit(BuildContext context, int i) async {
    final chat = SpellChat.of(context); // the dialog's route is outside it
    final text = await showDialog<String>(
      context: context,
      builder: (_) => SpellChat(chat, child: _ReplyDialog(replies.value[i])),
    );
    onDone();
    if (text == null) return;
    replies.value = [...replies.value]
      ..[i] = (
        quote: replies.value[i].quote,
        text: text.trim(),
        from: replies.value[i].from,
      );
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (i, r) in replies.value.indexed)
        _ReplyCard(
          r,
          // Its place now: the box renumbers as cards come and go, as the
          // message will be written ([withReplies]).
          number: ReplyNumber.numbered(replies.value.length) ? i + 1 : null,
          onTap: () => _edit(context, i),
          onRemove: () => replies.value = [...replies.value]..removeAt(i),
        ),
    ],
  );
}

class _ReplyCard extends StatelessWidget {
  const new(
    this.reply, {
    required this.onTap,
    required this.onRemove,
    this.number,
  });

  final Reply reply;

  /// Its number in the message, when there are two or more ([ReplyNumber]).
  final int? number;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final r = reply;
    return Hover(
      builder: (context, {required hover}) => Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 168,
            // Taller with the text (the phone's is 1.15 times the Mac's).
            height: MediaQuery.textScalerOf(context).scale(68),
            decoration: BoxDecoration(
              color: t.lifted,
              borderRadius: BorderRadius.circular(NushiTheme.control),
            ),
            child: Tap(
              onTap: onTap,
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 5,
                    children: [
                      if (number case final n?) ReplyNumber(n),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (r.quote.isNotEmpty)
                              QuoteBlock(
                                r.quote,
                                maxLines: r.text.isEmpty ? 2 : 1,
                                size: 11.5,
                              ),
                            if (r.text.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                // Its lines run on, as many as fit.
                                child: Text(
                                  r.text.replaceAll(RegExp(r'\s+'), ' '),
                                  maxLines: r.quote.isEmpty ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.ui(t.text, size: 11.5),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text('Reply', style: theme.ui(t.textMuted, size: 11)),
                ],
              ),
            ),
          ),
          if (hover) RemoveBadge(onRemove),
        ],
      ),
    );
  }
}

/// A reply opened from its card: the quote, and its text to edit, which
/// grows as the reply box's does. Save (or Enter) returns the text,
/// Shift-Enter starts a line; Escape keeps it as it was.
class _ReplyDialog extends StatefulWidget {
  const new(this.reply);

  final Reply reply;

  @override
  State<_ReplyDialog> createState() => _ReplyDialogState();
}

class _ReplyDialogState extends State<_ReplyDialog> {
  late final _text = ComposerText()..text = widget.reply.text;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void save() => Navigator.pop(context, _text.text);
    return nushiDialog(
      'Reply',
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: SingleChildScrollView(child: QuoteBlock(widget.reply.quote)),
          ),
          ReplyField(
            _text,
            autofocus: true,
            onEnter: save,
            decoration: const InputDecoration(hintText: 'Your reply'),
          ),
        ],
      ),
      [
        Button(label: 'Cancel', onPressed: () => Navigator.pop(context)),
        Button(label: 'Save', kind: ButtonKind.primary, onPressed: save),
      ],
    );
  }
}
