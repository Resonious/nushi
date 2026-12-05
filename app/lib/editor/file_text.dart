import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

// A file's bytes as the editor's text and back (ADR 0096): the text has
// `\n` line ends only, and what made the bytes (a BOM, LF or CRLF) is kept
// apart, so a save writes the file as it was but for the edits.

/// How a file's text is written: with a UTF-8 byte order mark or not, its
/// lines ended by CRLF or LF.
@immutable
class FileCodec {
  const new({this.bom = false, this.crlf = false});

  final bool bom;
  final bool crlf;

  /// [text] (`\n` line ends) as this file's bytes.
  Uint8List encode(String text) {
    final body = utf8.encode(crlf ? text.replaceAll('\n', '\r\n') : text);
    if (!bom) return body;
    return Uint8List(body.length + 3)
      ..setRange(0, 3, _bom)
      ..setRange(3, body.length + 3, body);
  }

  /// Hears each chunk [encodeChunks] is handed, for the save's cost test
  /// (K12: the leaves' own chunks, no string of the whole file).
  @visibleForTesting
  static void Function(String chunk)? debugOnChunk;

  /// The text in [chunks] (in order; a chunk may end inside a surrogate
  /// pair) as this file's bytes, encoded chunk by chunk with no string of
  /// the whole built (W1, K12): the new editor's lines keep their own
  /// endings, so [crlf] is false there.
  Uint8List encodeChunks(Iterable<String> chunks) {
    final out = BytesBuilder(copy: false);
    if (bom) out.add(_bom);
    final sink = utf8.encoder.startChunkedConversion(_Bytes(out));
    for (final chunk in chunks) {
      debugOnChunk?.call(chunk);
      sink.add(crlf ? chunk.replaceAll('\n', '\r\n') : chunk);
    }
    sink.close();
    return out.takeBytes();
  }

  @override
  bool operator ==(Object other) =>
      other is FileCodec && other.bom == bom && other.crlf == crlf;

  @override
  int get hashCode => Object.hash(bom, crlf);
}

const _bom = [0xEF, 0xBB, 0xBF];

/// Encoded bytes collected as they come.
final class _Bytes implements Sink<List<int>> {
  const new(this.out);

  final BytesBuilder out;

  @override
  void add(List<int> data) => out.add(data);

  @override
  void close() {}
}

/// A file's text for the editor, or why it can't be edited.
typedef FileText = ({String text, FileCodec codec});

/// [bytes] as text the editor can edit and give back byte for byte, or the
/// reason it can't (a sentence ending "…", for "Read-only: …"): not strict
/// UTF-8, a NUL (not text), a CR alone, or lines ended both ways. With
/// [perLineEndings] (the new editor's, spec R6, R10) each line keeps its
/// own ending in the text, so lines ended both ways can be edited, and
/// the codec writes the text as it is (no `crlf`).
(FileText?, String?) decodeFile(
  List<int> bytes, {
  bool perLineEndings = false,
}) {
  final bom =
      bytes.length >= 3 &&
      bytes[0] == _bom[0] &&
      bytes[1] == _bom[1] &&
      bytes[2] == _bom[2];
  final String raw;
  try {
    raw = utf8.decode(bom ? bytes.sublist(3) : bytes);
  } on FormatException {
    return (null, 'it isn’t UTF-8 text.');
  }
  if (raw.contains('\u0000')) return (null, 'it isn’t text.');
  var crlf = 0;
  var lf = 0;
  for (var i = 0; i < raw.length; i++) {
    switch (raw.codeUnitAt(i)) {
      case 0x0D:
        if (i + 1 >= raw.length || raw.codeUnitAt(i + 1) != 0x0A) {
          return (null, 'it has a carriage return (CR) on its own.');
        }
        crlf++;
        i++;
      case 0x0A:
        lf++;
    }
  }
  if (perLineEndings) {
    final codec = FileCodec(bom: bom);
    // R8: what can't come back the same isn't edited (a BOM after the
    // first, which the decoder drops).
    if (!listEquals(codec.encode(raw), bytes)) {
      return (null, 'it wouldn’t be saved as it is.');
    }
    return ((text: raw, codec: codec), null);
  }
  if (crlf > 0 && lf > 0) {
    return (null, 'its lines end both in CRLF and LF.');
  }
  final codec = FileCodec(bom: bom, crlf: crlf > 0);
  final text = crlf > 0 ? raw.replaceAll('\r\n', '\n') : raw;
  // What can't come back the same isn't edited (a BOM after the first).
  if (!listEquals(codec.encode(text), bytes)) {
    return (null, 'it wouldn’t be saved as it is.');
  }
  return ((text: text, codec: codec), null);
}

/// Why the watch's [f] can't be edited, or null when it can: one past
/// what the watch sends (5 MiB, no data and no sum) is over the 1 MiB an
/// edit may be (Go's `filesave.MaxSize`), as one between them is; one
/// with no sum (the daemon sent no data) can't, and says nothing.
/// [perLineEndings] as the edit's engine decodes (R6, C-D18).
String? notEditable(WatchChatFileResponse f, {bool perLineEndings = false}) {
  if (f.tooLarge) return 'it’s over 1 MiB.';
  if (f.sha256.isEmpty) return '';
  if (!f.editable) {
    if (f.size > 1 << 20) return 'it’s over 1 MiB.';
    if (f.readOnly) return 'its permissions don’t let you write it.';
    return 'it has more than one hard link.';
  }
  final (_, why) = decodeFile(f.data, perLineEndings: perLineEndings);
  return why;
}
