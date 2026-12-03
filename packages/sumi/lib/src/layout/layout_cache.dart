// The cache counts its re-keys in CodeTextStats, marked for tests so
// hosts never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:ui' as ui;

import 'package:meta/meta.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/widget/stats.dart';
import 'package:sumi/src/widget/theme.dart';

/// What a cache entry was built for (B.2.7), B.2.7's fields with the
/// scaled font size and a chunk's start cells: a lookup whose key differs
/// rebuilds the entry. [text] is compared with `identical`, which is free:
/// the core's tree keeps an untouched line's `String` object (A.2.1).
@immutable
final class CacheKey {
  /// The key of a line, or chunk, of [text].
  const new({
    required this.text,
    required this.spanVersion,
    required this.tabSize,
    required this.width,
    required this.theme,
    required this.fontSize,
    required this.startCells,
    this.lead = 0,
  });

  /// The piece's model text.
  final String text;

  /// The line's span version.
  final int spanVersion;

  /// Tab stops in cells.
  final int tabSize;

  /// The wrap width; null unwrapped.
  final double? width;

  /// The theme it was drawn with.
  final CodeTextTheme theme;

  /// The font size after the text scaler (B.2.1): unwrapped, a text size
  /// change leaves the width null, so the size itself tells the entries
  /// apart.
  final double fontSize;

  /// The display cells before the piece in its line (a long line's later
  /// chunk, RW12): its tab stops move when the worker's exact cells land
  /// or an earlier chunk changes.
  final int startCells;

  /// Where the piece's first row starts: the x its long line's previous
  /// chunk ends at, wrapped (B.2.4); 0 on a row of its own.
  final double lead;

  /// Whether an entry built for [other] serves this key.
  bool matches(CacheKey other) =>
      identical(other.text, text) &&
      other.spanVersion == spanVersion &&
      other.tabSize == tabSize &&
      other.width == width &&
      other.theme == theme &&
      other.fontSize == fontSize &&
      other.startCells == startCells &&
      other.lead == lead;
}

/// One laid-out line or chunk (B.2.7): its display, plain paragraph,
/// measured rows and width, and one ink slot per fill colour (B.3.3), null
/// meaning every run reads on that fill and the plain paragraph is drawn.
final class CacheEntry {
  /// An entry for [key].
  new({
    required this.key,
    required this.display,
    required this.plain,
    required this.rows,
    required this.widthPx,
  });

  /// What it was built for.
  final CacheKey key;

  /// The display text and column map.
  final LineDisplay display;

  /// The plain paragraph.
  final ui.Paragraph plain;

  /// Rows at its width.
  final int rows;

  /// Its widest row in pixels.
  final double widthPx;

  /// Where its last row's text ends, once asked (`LaidLine.endX`).
  double? endX;

  /// Ink paragraphs by fill colour value (`Color.toARGB32()`).
  final Map<int, ui.Paragraph?> ink = {};
}

/// The paragraph cache of one render box (B.2.7, B-D4): entries keyed by
/// (line at the current version, chunk), re-keyed on each document change,
/// evicted by CLOCK second chance once it holds [maxParagraphs] paragraphs
/// (plain and ink together) or [maxUnits] laid-out units, whichever fills
/// first; every evicted paragraph is disposed, and [dispose] disposes them
/// all. Internal.
///
/// Entries used since the last [nextFrame] are never evicted, so a frame
/// never paints a paragraph its own layout disposed. Entries dropped by
/// [rekey], [drop] or a stale lookup may still be held by the rows of the
/// last layout, so their paragraphs are disposed at the next [nextFrame]
/// (or [dispose]) instead of at once.
final class LayoutCache {
  /// An empty cache with the given bounds (O33's starting values).
  new({this.maxParagraphs = 1500, this.maxUnits = 2000000});

  /// The most paragraphs it holds.
  final int maxParagraphs;

  /// The most laid-out UTF-16 units it holds.
  final int maxUnits;

  /// Slots by (line, chunk), oldest first: the clock's order.
  Map<(int, int), _Slot> _slots = {};
  final List<ui.Paragraph> _retired = [];
  int _paragraphs = 0;
  int _units = 0;
  int _frame = 0;

  /// The chunks over 0 held per line, so dropping a line visits only its
  /// own slots.
  Map<int, Set<int>> _chunksOf = {};

  /// Tests: slots [drop] visited.
  @visibleForTesting
  int debugDropVisits = 0;

  /// Paragraphs held, plain and ink.
  int get paragraphs => _paragraphs;

  /// Laid-out units held.
  int get units => _units;

  /// Starts a layout: what the last one used may be evicted again, and
  /// what was dropped since is disposed.
  void nextFrame() {
    _frame++;
    for (final p in _retired) {
      p.dispose();
    }
    _retired.clear();
  }

  /// The entry of [line]'s [chunk] when one built for a key that
  /// [key] matches is held; null otherwise (a stale one is dropped).
  CacheEntry? entryFor(int line, int chunk, CacheKey key) {
    final at = (line, chunk);
    final slot = _slots[at];
    if (slot == null) return null;
    if (!key.matches(slot.entry.key)) {
      _slots.remove(at);
      _forget(at, slot.entry, retire: true);
      return null;
    }
    slot
      ..used = true
      ..frame = _frame;
    return slot.entry;
  }

  /// Holds [entry] for [line]'s [chunk], replacing (and disposing) any
  /// entry there, then evicts.
  void put(int line, int chunk, CacheEntry entry) {
    final at = (line, chunk);
    final old = _slots.remove(at);
    if (old != null) _forget(at, old.entry, retire: true);
    _slots[at] = _Slot(entry, _frame);
    if (chunk > 0) (_chunksOf[line] ??= {}).add(chunk);
    _paragraphs += _paragraphsOf(entry);
    _units += _unitsOf(entry);
    evict();
  }

  /// Keeps [paragraph] as [entry]'s ink for [fill] (null: the plain one
  /// reads on it), when [entry] is still held for [line]'s [chunk];
  /// returns whether it was kept. A paragraph not kept is the caller's to
  /// dispose.
  bool setInk(
    int line,
    int chunk,
    CacheEntry entry,
    int fill,
    ui.Paragraph? paragraph,
  ) {
    final slot = _slots[(line, chunk)];
    if (slot == null || !identical(slot.entry, entry)) return false;
    final old = entry.ink[fill];
    if (old != null) {
      _paragraphs--;
      _units -= entry.display.text.length;
      _retired.add(old);
    }
    entry.ink[fill] = paragraph;
    if (paragraph != null) {
      _paragraphs++;
      _units += entry.display.text.length;
    }
    slot.frame = _frame;
    evict();
    return true;
  }

  /// Evicts until both bounds hold, disposing what goes.
  void evict() {
    var kept = 0;
    while ((_paragraphs > maxParagraphs || _units > maxUnits) &&
        kept < _slots.length) {
      final at = _slots.keys.first;
      final slot = _slots.remove(at)!;
      if (slot.frame == _frame || slot.used) {
        // This frame's entries stay; a used one gets its second chance.
        if (slot.frame == _frame) kept++;
        slot.used = false;
        _slots[at] = slot;
        continue;
      }
      kept = 0;
      _forget(at, slot.entry, retire: false);
    }
  }

  /// Re-keys after a document change: entries of changed lines dropped,
  /// those below shifted by the line delta, counted in
  /// `CodeTextStats.cacheRekeys`.
  void rekey(LineSplices splices) {
    if (splices.list.isEmpty || _slots.isEmpty) return;
    final next = <(int, int), _Slot>{};
    for (final MapEntry(key: at, value: slot) in _slots.entries) {
      final line = splices.mapLine(at.$1);
      if (line == at.$1) {
        next[at] = slot;
        continue;
      }
      CodeTextStats.cacheRekeys++;
      if (line < 0) {
        _forget(at, slot.entry, retire: true);
      } else {
        next[(line, at.$2)] = slot;
      }
    }
    _slots = next;
    _chunksOf = {};
    for (final (line, chunk) in next.keys) {
      if (chunk > 0) (_chunksOf[line] ??= {}).add(chunk);
    }
  }

  /// Drops [line]'s entries (its spans changed), visiting only its own.
  void drop(int line) {
    debugDropVisits++;
    final first = _slots.remove((line, 0));
    if (first != null) _forget((line, 0), first.entry, retire: true);
    final chunks = _chunksOf.remove(line);
    if (chunks == null) return;
    for (final chunk in chunks) {
      debugDropVisits++;
      final at = (line, chunk);
      final slot = _slots.remove(at);
      if (slot != null) _forget(at, slot.entry, retire: true);
    }
  }

  /// Drops every entry, disposing every paragraph.
  void dispose() {
    for (final MapEntry(key: at, value: slot) in _slots.entries) {
      _forget(at, slot.entry, retire: false);
    }
    _slots.clear();
    _chunksOf.clear();
    nextFrame();
  }

  /// Tests: the entries held.
  @visibleForTesting
  Iterable<CacheEntry> get debugEntries => _slots.values.map((s) => s.entry);

  /// Takes a removed entry's paragraphs off the count, and disposes them
  /// now, or at the next frame when [retire].
  void _forget((int, int) at, CacheEntry entry, {required bool retire}) {
    if (at.$2 > 0) {
      final chunks = _chunksOf[at.$1];
      if (chunks != null && chunks.remove(at.$2) && chunks.isEmpty) {
        _chunksOf.remove(at.$1);
      }
    }
    _paragraphs -= _paragraphsOf(entry);
    _units -= _unitsOf(entry);
    final paragraphs = [entry.plain, ...entry.ink.values.nonNulls];
    entry.ink.clear();
    if (retire) {
      _retired.addAll(paragraphs);
    } else {
      for (final p in paragraphs) {
        p.dispose();
      }
    }
  }

  static int _paragraphsOf(CacheEntry entry) =>
      1 + entry.ink.values.nonNulls.length;

  static int _unitsOf(CacheEntry entry) =>
      _paragraphsOf(entry) * entry.display.text.length;
}

/// One held entry with its clock state.
final class _Slot {
  new(this.entry, this.frame);

  final CacheEntry entry;

  /// Looked up since the clock last passed it.
  bool used = false;

  /// The frame that last used it.
  int frame;
}
