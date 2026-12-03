import 'package:sumi/src/display/chunk_leads.dart';
import 'package:sumi/src/display/long_line_rows.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:test/test.dart';

/// 20 narrow columns of 10 a row.
const _wrap = WrapMetrics(
  wrap: true,
  width: 200,
  narrowAdvance: 10,
  wideAdvance: 17,
);

/// Four chunks of [unit] repeated, each [length] units.
List<String> _chunks(String unit, int length) => [
  for (var i = 0; i < 4; i++) (unit * length).substring(0, length),
];

void main() {
  // B.2.4 (ruling 2026-12-03): a wrapped long line's chunk goes on along
  // the row its previous chunk ends on.
  group('chunk leads', () {
    test('a lead follows the chunk before it until pinned', () {
      final leads = ChunkLeads(4);
      expect(leads.known(0), 0);
      expect(leads.known(2), isNull);
      expect(leads.follow(2, 30), isTrue);
      expect(leads.known(2), 30);
      expect(leads.follow(2, 30), isFalse);
      expect(leads.follow(2, 50), isTrue);
      leads
        ..setJoined(2, joined: true)
        ..pin(2, 2);
      // Pinned: the lead holds; an end within the slack meets it, one past
      // it detaches the first row.
      expect(leads.follow(2, 50.2), isFalse);
      expect(leads.detached(2), isFalse);
      expect(leads.follow(2, 70), isFalse);
      expect(leads.known(2), 50);
      expect(leads.detached(2), isTrue);
      expect(leads.joins(2, 50), isFalse);
      leads.pin(0, -1);
      expect(leads.follow(2, 70), isTrue);
      expect(leads.detached(2), isFalse);
    });

    test('a pin holds the chunks above joined to it', () {
      final leads = ChunkLeads(4)
        ..fix(1, 10)
        ..fix(2, 20)
        ..fix(3, 30)
        ..setJoined(2, joined: true)
        ..setJoined(3, joined: true)
        ..pin(3, 3);
      // 1 and 2 hold: 2 and 3 joined below them; 1's own join is not asked.
      expect(leads.follow(1, 15), isFalse);
      expect(leads.follow(2, 25), isFalse);
      leads.setJoined(3, joined: false);
      expect(leads.follow(1, 15), isTrue);
    });

    test('a cold chunk keeps the lead it was laid out with', () {
      final leads = ChunkLeads(3)..fix(2, 0);
      expect(leads.known(2), 0);
      leads.fix(2, 40);
      expect(leads.known(2), 0);
      leads.clear();
      expect(leads.known(2), isNull);
      expect(leads.known(0), 0);
    });

    test('an edit keeps the leads before it', () {
      final leads = ChunkLeads(5)
        ..fix(1, 10)
        ..fix(2, 20)
        ..fix(3, 30)
        ..fix(4, 40);
      // Chunk 2 replaced by two: 0, 1, 2 hold up to the change, the chunk
      // after it starts elsewhere, the last keeps its own.
      final edited = leads.edited(6, 2, 2);
      expect(
        [for (var i = 0; i < 6; i++) edited.known(i)],
        [0, 10, 20, null, null, 40],
      );
    });
  });

  group('long line rows with leads', () {
    test('a joined chunk adds its rows but the one it shares', () {
      final rows = LongLineRows.of(_chunks('a', 50), _wrap, 4, exact: true);
      // 50 cells a chunk, estimated alone with the slack: 4 rows each.
      expect(rows.rows, 16);
      rows.setMeasured(0, 3, lead: 0, endX: 100);
      expect(rows.rows, 15);
      expect(rows.leadOf(1), 100);
      rows.setMeasured(1, 3, lead: 100, endX: 0);
      expect(rows.joined(1), isTrue);
      expect(rows.chunkRows(1), 2);
      expect(rows.rowOfChunk(1), 3);
      expect(rows.paragraphRow(1), 2);
      expect(rows.rows, 13);
      // A chunk ending a row exactly gives the next none: it starts one.
      expect(rows.leadOf(2), 0);
      rows.setMeasured(2, 3, lead: 0, endX: 100);
      expect(rows.joined(2), isFalse);
      expect(rows.paragraphRow(2), rows.rowOfChunk(2));
    });

    test('a pinned chunk the chunk before no longer meets detaches', () {
      final rows = LongLineRows.of(_chunks('a', 50), _wrap, 4, exact: true)
        ..setMeasured(0, 3, lead: 0, endX: 100)
        ..setMeasured(1, 3, lead: 100, endX: 0)
        ..pinShown(1, 1);
      final before = rows.rows;
      rows.setMeasured(0, 3, lead: 0, endX: 140);
      expect(rows.leadOf(1), 100);
      expect(rows.joined(1), isFalse);
      expect(rows.rows, before + 1);
      rows.setMeasured(0, 3, lead: 0, endX: 100);
      expect(rows.joined(1), isTrue);
      expect(rows.rows, before);
    });

    test('a cold chunk after text broken only by width guesses', () {
      final letters = LongLineRows.of(_chunks('ab', 50), _wrap, 4, exact: true);
      // 50 cells before chunk 1 at 20 a row: 10 into its row.
      expect(letters.leadOf(1), 100);
      expect(letters.leadOf(2), 0, reason: '100 cells: a row starts there');
      final words = LongLineRows.of(_chunks('ab ', 51), _wrap, 4, exact: true);
      expect(words.leadOf(1), 0, reason: 'cut after a space');
    });

    test('new metrics forget every lead', () {
      final rows = LongLineRows.of(_chunks('a', 50), _wrap, 4, exact: true)
        ..setMeasured(0, 3, lead: 0, endX: 120);
      expect(rows.leadOf(1), 120);
      rows.setMetrics(_wrap);
      expect(rows.leadOf(1), 100, reason: 'the guess again');
    });
  });
}
