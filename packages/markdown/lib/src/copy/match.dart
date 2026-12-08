import 'package:flutter/rendering.dart';
import 'package:markdown_view/src/copy/markers.dart';
import 'package:markdown_view/src/copy/slots.dart';

/// One laid-out thing of a body and the slot it shows: a paragraph (with
/// where each of a run's segments sits in its text) or an atom.
final class SlotMatch {
  /// [shown] matched to [slot]; [spans] the start and end of each of a
  /// run's segments in the paragraph's text.
  const new(this.shown, this.slot, [this.spans = const []]);

  /// The paragraph, or the atom's mark.
  final RenderObject shown;

  /// What it shows.
  final Slot slot;

  /// Where each segment of a [RunSlot] sits in the paragraph's text; a
  /// chip's is one placeholder long when drawn as a chip.
  final List<(int, int)> spans;
}

/// [source]'s body matched to [slots], in order: every selectable
/// paragraph outside an atom must show exactly the next slot, every atom
/// be the next one, and no slot be left; else null (the body is copied as
/// shown). Never a search: each must be at exactly the next place.
List<SlotMatch>? matchSlots(RenderMarkdownSource source, List<Slot> slots) {
  final out = <SlotMatch>[];
  var next = 0;
  var ok = true;
  // A rule lays out nothing selectable.
  void skipRules() {
    while (next < slots.length && slots[next] is RuleSlot) {
      next++;
    }
  }

  void visit(RenderObject o) {
    if (!ok) return;
    skipRules();
    final slot = next < slots.length ? slots[next] : null;
    if (o is RenderMarkdownAtom) {
      ok = slot is AtomSlot && sameAtom(o.element, slot.element);
      if (ok) out.add(SlotMatch(o, slot!));
      next++;
      return;
    }
    if (o is RenderParagraph) {
      // Not selectable: never part of a selection.
      if (o.registrar == null) return;
      final spans = slot == null ? null : _match(o, slot);
      ok = spans != null;
      if (spans != null) out.add(SlotMatch(o, slot!, spans));
      next++;
      return;
    }
    o.visitChildren(visit);
  }

  source.visitChildren(visit);
  skipRules();
  return ok && next == slots.length ? out : null;
}

/// Where [slot]'s segments sit in [p]'s text, or null when [p] doesn't
/// show it.
List<(int, int)>? _match(RenderParagraph p, Slot slot) {
  final text = p.text.toPlainText(includeSemanticsLabels: false);
  if (slot is BulletSlot || slot is BoxSlot) {
    return text == slot.shown ? [(0, text.length)] : null;
  }
  if (slot is! RunSlot) return null;
  final widgets = <RenderObject>[];
  p.visitChildren(widgets.add);
  var at = 0;
  var widget = 0;
  // The next character is a widget drawing [element].
  bool atomAt(int i, Segment s) {
    if (i >= text.length || text[i] != placeholder) return false;
    if (widget >= widgets.length) return false;
    final atom = _atomIn(widgets[widget]);
    final element = switch (s) {
      AtomSegment(:final element) || ChipSegment(:final element) => element,
      TextSegment() => null,
    };
    return atom != null && element != null && sameAtom(atom.element, element);
  }

  final spans = <(int, int)>[];
  for (final s in slot.segments) {
    final start = at;
    switch (s) {
      case TextSegment(:final shown):
        if (!text.startsWith(shown, at)) return null;
        at += shown.length;
      case AtomSegment(:final count):
        for (var i = 0; i < count; i++) {
          if (!atomAt(at, s)) return null;
          at++;
          widget++;
        }
      case ChipSegment(text: final shown):
        if (atomAt(at, s)) {
          at++;
          widget++;
        } else if (text.startsWith(shown, at)) {
          at += shown.length;
        } else {
          return null;
        }
    }
    spans.add((start, at));
  }
  return at == text.length ? spans : null;
}

/// The atom mark at or under [o], the widget a placeholder stands for.
RenderMarkdownAtom? _atomIn(RenderObject o) {
  if (o is RenderMarkdownAtom) return o;
  RenderMarkdownAtom? found;
  o.visitChildren((c) => found ??= _atomIn(c));
  return found;
}
