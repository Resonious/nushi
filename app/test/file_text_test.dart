import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/file_text.dart';
import 'package:nushi/editor/merge_lines.dart';
import 'package:sumi/core.dart' show LineEdit;

void main() {
  test('a file comes back byte for byte: BOM, CRLF, no final newline', () {
    for (final bytes in [
      utf8.encode('a\nb\n'),
      utf8.encode('a\r\nb'),
      [0xEF, 0xBB, 0xBF, ...utf8.encode('é\r\n')],
      utf8.encode(''),
      utf8.encode('no newline'),
    ]) {
      final (file, why) = decodeFile(bytes);
      expect(why, isNull, reason: '$bytes');
      expect(file!.text.contains('\r'), isFalse);
      expect(file.codec.encode(file.text), bytes);
    }
    final (crlf, _) = decodeFile(utf8.encode('a\r\nb\r\n'));
    expect(crlf!.text, 'a\nb\n');
    expect(crlf.codec.encode('a\nc\nd'), utf8.encode('a\r\nc\r\nd'));
  });

  test('what can’t be edited says why', () {
    for (final (bytes, why) in [
      ([0xFF, 0xFE, 0x41], 'UTF-8'),
      (utf8.encode('a\u0000b'), 'isn’t text'),
      (utf8.encode('a\rb'), 'carriage return'),
      (utf8.encode('a\r\nb\nc'), 'both'),
      ([0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF], 'saved as it is'),
    ]) {
      final (file, reason) = decodeFile(bytes);
      expect(file, isNull);
      expect(reason, contains(why));
    }
    // R8 on the new editor's path too: what can't come back byte for byte
    // (a second BOM, which the decoder drops) is not edited.
    for (final bytes in [
      [0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF, ...utf8.encode('a\n')],
      [0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF],
    ]) {
      final (file, reason) = decodeFile(bytes, perLineEndings: true);
      expect(file, isNull, reason: '$bytes');
      expect(reason, contains('saved as it is'));
    }
  });

  // W1, K12: the new editor's text is encoded chunk by chunk, a BOM first,
  // a surrogate pair split between two chunks kept whole.
  test('chunks encode as the whole text does', () {
    const codec = FileCodec(bom: true);
    final chunks = ['a\r\n😀'.substring(0, 4), '😀'.substring(1), '\nb'];
    expect(codec.encodeChunks(chunks), [
      0xEF,
      0xBB,
      0xBF,
      ...utf8.encode('a\r\n😀\nb'),
    ]);
    const crlf = FileCodec(crlf: true);
    expect(crlf.encodeChunks(['a\n', 'b']), crlf.encode('a\nb'));
    expect(const FileCodec().encodeChunks(const []), isEmpty);
  });

  group('mergeLines', () {
    const base = 'one\ntwo\nthree\nfour\nfive\n';
    test('changes apart merge', () {
      expect(
        mergeLines(
          base,
          'ONE\ntwo\nthree\nfour\nfive\n',
          base.replaceAll('five', 'FIVE'),
        ),
        'ONE\ntwo\nthree\nfour\nFIVE\n',
      );
      // One side only, or both the same.
      expect(mergeLines(base, base, 'x\n'), 'x\n');
      expect(mergeLines(base, 'x\n', base), 'x\n');
      expect(mergeLines(base, 'x\n', 'x\n'), 'x\n');
      // An insertion and a deletion apart.
      expect(
        mergeLines(base, 'zero\n$base', 'one\ntwo\nthree\nfour\n'),
        'zero\none\ntwo\nthree\nfour\n',
      );
    });

    test('changes that overlap or touch conflict', () {
      expect(
        mergeLines(
          base,
          base.replaceAll('two', 'TWO'),
          base.replaceAll('two', '2'),
        ),
        isNull,
      );
      // Neighbouring lines.
      expect(
        mergeLines(
          base,
          base.replaceAll('two', 'TWO'),
          base.replaceAll('three', '3'),
        ),
        isNull,
      );
      // Two insertions at one place.
      expect(mergeLines(base, 'a\n$base', 'b\n$base'), isNull);
    });
  });

  // R6, R10: the new editor's decoding keeps each line's own ending, so a
  // file with both CRLF and LF lines can be edited; a CR alone still
  // can't.
  test('per-line endings keep each line’s ending', () {
    final bytes = utf8.encode('a\r\nb\nc');
    final (file, why) = decodeFile(bytes, perLineEndings: true);
    expect(why, isNull);
    expect(file!.text, 'a\r\nb\nc');
    expect(file.codec.crlf, isFalse);
    expect(file.codec.encode(file.text), bytes);
    final bom = [0xEF, 0xBB, 0xBF, ...utf8.encode('x\r\ny')];
    final (withBom, _) = decodeFile(bom, perLineEndings: true);
    expect(withBom!.codec.encode(withBom.text), bom);
    final (cr, reason) = decodeFile(utf8.encode('a\rb'), perLineEndings: true);
    expect(cr, isNull);
    expect(reason, contains('carriage return'));
  });

  group('mergeLineEdits', () {
    /// [lines] (raw, with terminators) with [edits] applied, last first.
    List<String> applied(List<String> lines, List<LineEdit> edits) {
      final out = [...lines];
      final sorted = [...edits]..sort((a, b) => b.fromLine - a.fromLine);
      for (final e in sorted) {
        out.replaceRange(e.fromLine, e.toLine, e.rawLines);
      }
      return out;
    }

    List<String> raw(String text) {
      final lines = text.split('\n');
      final last = lines.removeLast();
      return [for (final l in lines) '$l\n', if (last.isNotEmpty) last];
    }

    // C5: a run both sides changed alike emits no edit into mine (it would
    // cut the user's own undo step); theirs' other change does.
    test('a same-change run emits no edit', () {
      final base = raw('one\ntwo\nthree\nfour\nfive\n');
      final mine = raw('one\nTWO\nthree\nfour\nfive\n');
      final theirs = raw('one\nTWO\nthree\nfour\nFIVE\n');
      final merge = mergeLineEdits(base, mine, theirs)!;
      expect(merge.intoMine, hasLength(1));
      expect(merge.intoMine.single.fromLine, 4);
      expect(
        applied(mine, merge.intoMine),
        raw('one\nTWO\nthree\nfour\nFIVE\n'),
      );
      expect(applied(base, merge.intoBase), theirs);
    });

    // C13: a mixed-ending file, the disk edits line 10, the editor line 1:
    // merged, and every untouched line's bytes as they were.
    test('mixed endings merge with every untouched line kept', () {
      final base = [
        for (var i = 0; i < 20; i++) 'line $i${i.isEven ? '\r\n' : '\n'}',
      ];
      final mine = [...base]..[1] = 'mine 1\n';
      final theirs = [...base]..[10] = 'theirs 10\r\n';
      final merge = mergeLineEdits(base, mine, theirs)!;
      final merged = applied(mine, merge.intoMine);
      expect(merged[1], 'mine 1\n');
      expect(merged[10], 'theirs 10\r\n');
      for (var i = 0; i < 20; i++) {
        if (i != 1 && i != 10) expect(merged[i], base[i], reason: 'line $i');
      }
    });

    // C5, C11: with more than 32 edits (List.sort is not stable there),
    // theirs inserting lines at a line whose ending it also changed: both
    // lists come sorted and apart, so the controller takes them, and they
    // give theirs (into the base) and mine with theirs' changes.
    test('many ending edits with insertions stay sorted and apart', () {
      for (var seed = 0; seed < 60; seed++) {
        final random = Random(seed);
        final n = 40 + random.nextInt(200);
        final base = [for (var i = 0; i < n; i++) 'line $i\n'];
        final mine = [...base]..[0] = 'mine 0\n';
        final theirs = [
          for (var i = 0; i < n; i++)
            if (i.isEven) 'line $i\r\n' else base[i],
        ];
        final at = 2 + 2 * random.nextInt((n - 4) ~/ 2);
        theirs.insertAll(at, [for (var k = 0; k < 5; k++) 'new $k\r\n']);
        final merge = mergeLineEdits(base, mine, theirs);
        expect(merge, isNotNull, reason: 'seed $seed');
        for (final edits in [merge!.intoMine, merge.intoBase]) {
          for (var i = 1; i < edits.length; i++) {
            expect(
              edits[i].fromLine,
              greaterThan(edits[i - 1].toLine),
              reason: 'seed $seed: edits sorted and apart',
            );
          }
        }
        expect(applied(base, merge.intoBase), theirs, reason: 'seed $seed');
        final merged = applied(mine, merge.intoMine);
        expect(merged[0], 'mine 0\n', reason: 'seed $seed');
        expect(merged.skip(1), theirs.skip(1), reason: 'seed $seed');
      }
    });

    // C13: an endings-only change on disk is no text change for the
    // diff: with a dirty edit it merges as ending-only edits.
    test('an endings-only change on disk merges into a dirty edit', () {
      final base = ['a\n', 'b\n', 'c\n'];
      final mine = ['a\n', 'B\n', 'c\n'];
      final theirs = ['a\r\n', 'b\r\n', 'c\r\n'];
      final merge = mergeLineEdits(base, mine, theirs)!;
      final merged = applied(mine, merge.intoMine);
      expect(merged, ['a\r\n', 'B\n', 'c\r\n']);
      expect(applied(base, merge.intoBase), theirs);
    });

    // A final newline added or taken away changes the last line's text,
    // which no ending-only edit can carry.
    test('a final newline on disk merges as a change of the last line', () {
      final base = ['a\n', 'b\n', 'c'];
      final mine = ['A\n', 'b\n', 'c'];
      final added = ['a\n', 'b\n', 'c\n', ''];
      final merge = mergeLineEdits(base, mine, added)!;
      expect(applied(mine, merge.intoMine), ['A\n', 'b\n', 'c\n', '']);
      expect(applied(base, merge.intoBase), added);
      // Mine's change apart from theirs: a line between.
      final longer = ['a\n', 'x\n', 'b\n', 'c'];
      final gone = ['a\n', 'x\n', 'b'];
      final taken = mergeLineEdits(longer, ['A\n', ...longer.skip(1)], gone)!;
      expect(applied(['A\n', ...longer.skip(1)], taken.intoMine), [
        'A\n',
        'x\n',
        'b',
      ]);
      expect(applied(longer, taken.intoBase), gone);
    });

    // Edits meeting at a line are one, and none overlaps another: an
    // insertion before a line whose ending changed, and lines added at
    // the end beside an ending changed on the line above.
    test('edits that meet are joined', () {
      final base = ['a\n', '\n', 'c\n', ''];
      final mine = ['a\n', '\n', 'C\n', ''];
      final theirs = ['a\n', 'new\n', '\r\n', 'c\n', ''];
      final merge = mergeLineEdits(base, mine, theirs)!;
      expect(merge.intoMine, hasLength(1));
      expect(applied(mine, merge.intoMine), [
        'a\n',
        'new\n',
        '\r\n',
        'C\n',
        '',
      ]);
      expect(merge.intoBase, hasLength(1));
      expect(applied(base, merge.intoBase), theirs);
    });

    // A change of mine's own ending stays: theirs' ending lands only
    // where mine kept the base's.
    test('mine’s own ending change is kept', () {
      final base = ['a\n', 'b\n', ''];
      final mine = ['a\r\n', 'b\n', ''];
      final theirs = ['a\r\n', 'b\r\n', ''];
      final merge = mergeLineEdits(base, mine, theirs)!;
      expect(applied(mine, merge.intoMine), theirs);
      expect(merge.intoMine.single.fromLine, 1);
    });

    // Past the lines a merge tries, no merge: a conflict.
    test('too many lines is a conflict', () {
      final big = [for (var i = 0; i < 10001; i++) 'l$i\n'];
      expect(mergeLineEdits(big, [...big]..[0] = 'x\n', [...big]), isNull);
    });

    // On LF text ending in a newline the edits merge as mergeLines does,
    // conflicts included, and theirs' edits make theirs of the base.
    test('agrees with mergeLines on random edits', () {
      const pool = ['a', 'b', 'c', '', '{', '}', 'return x;'];
      for (var seed = 1; seed <= 200; seed++) {
        final r = Random(seed);
        List<String> edited(List<String> from) {
          final out = [...from];
          for (var n = r.nextInt(3); n >= 0; n--) {
            final at = r.nextInt(out.length);
            switch (r.nextInt(3)) {
              case 0:
                out.insert(at, pool[r.nextInt(pool.length)]);
              case 1 when out.length > 1:
                out.removeAt(at);
              default:
                out[at] = pool[r.nextInt(pool.length)];
            }
          }
          return out;
        }

        final base = [
          for (var i = 0; i < 12; i++) pool[r.nextInt(pool.length)],
        ];
        final mine = edited(base);
        final theirs = edited(base);
        String text(List<String> lines) => lines.map((l) => '$l\n').join();
        final want = mergeLines(text(base), text(mine), text(theirs));
        final got = mergeLineEdits(
          raw(text(base)),
          raw(text(mine)),
          raw(text(theirs)),
        );
        final reason = 'seed $seed';
        expect(got == null, want == null, reason: reason);
        if (got == null) continue;
        expect(
          applied(raw(text(mine)), got.intoMine).join(),
          want,
          reason: reason,
        );
        expect(
          applied(raw(text(base)), got.intoBase).join(),
          text(theirs),
          reason: reason,
        );
      }
    });

    // C6 on raw lines: changes that overlap still conflict.
    test('overlapping changes conflict', () {
      final base = ['one\n', 'two\n', 'three\n'];
      expect(
        mergeLineEdits(
          base,
          ['one\n', 'TWO\n', 'three\n'],
          ['one\n', '2\n', 'three\n'],
        ),
        isNull,
      );
    });
  });
}
