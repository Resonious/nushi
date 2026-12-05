import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/editor/code_edit_buffer.dart';
import 'package:nushi/editor/merge_lines.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart' show CoreStats;

// sumi's engine behind the seam (spec C.1.6): its text as a snapshot with
// each line's own ending, and a dirty merge's new base built from the old
// one (C5, K28).

void main() {
  test('a snapshot keeps each line’s ending and joins nothing', () {
    const raw = 'one\r\ntwo\nthree\r\n';
    final t = DocText(CodeDocument.fromRaw(raw));
    CoreStats.unitsJoined = 0;
    expect(t.rawLines(), ['one\r\n', 'two\n', 'three\r\n', '']);
    expect(t.rawChunks().join(), raw);
    expect(t.sameRaw(raw), isTrue);
    expect(t.sameRaw('one\ntwo\nthree\n'), isFalse);
    expect(CoreStats.unitsJoined, 0);
  });

  test('edits make the new base, sharing what they leave alone', () {
    final lines = [
      for (var i = 0; i < 400; i++) 'line $i${i.isEven ? '\r\n' : '\n'}',
    ];
    final base = DocText(CodeDocument.fromRaw(lines.join()));
    final theirs = [...lines]
      ..[3] = 'three\n'
      ..insert(200, 'added\r\n')
      ..[398] = 'line 398\n';
    final edits = mergeLineEdits(lines, lines, theirs)!.intoBase;
    final next = base.withEdits(edits);
    expect(next.document.toRawString(), theirs.join());
    // The leaves no edit touched are the old ones (K28).
    final old = base.document.debugLeaves.toSet();
    final kept = next.document.debugLeaves.where(old.contains).length;
    expect(kept, greaterThan(0));
  });

  test('edits through the last line and a final newline', () {
    final base = DocText(CodeDocument.fromRaw('a\nb\nc'));
    final next = base.withEdits([
      (fromLine: 2, toLine: 3, rawLines: ['c\n', 'd\n', '']),
    ]);
    expect(next.document.toRawString(), 'a\nb\nc\nd\n');
    final gone = next.withEdits([
      (fromLine: 1, toLine: 4, rawLines: ['b']),
    ]);
    expect(gone.document.toRawString(), 'a\nb');
  });

  test('raw lines of a text match the document’s', () {
    for (final raw in ['', 'a', 'a\n', 'a\r\nb', 'a\rb\n\n']) {
      expect(
        rawLinesOf(raw),
        CodeDocument.fromRaw(raw).rawLines().toList(),
        reason: raw,
      );
    }
  });
}
