import 'dart:typed_data';

import 'package:daemon_transport/src/gzip.dart';

/// [data] in a gzip member of stored (uncompressed) blocks: a gzip that
/// zlib, the browser and the inflater must all read alike.
Uint8List gzipStored(Uint8List data) {
  final out = BytesBuilder(copy: false)
    ..add(const [0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 255]);
  var at = 0;
  do {
    final n = data.length - at < 0xffff ? data.length - at : 0xffff;
    final last = at + n == data.length;
    out
      ..addByte(last ? 1 : 0)
      ..add([n & 0xff, n >> 8, ~n & 0xff, (~n >> 8) & 0xff])
      ..add(Uint8List.sublistView(data, at, at + n));
    at += n;
  } while (at < data.length);
  final crc = crc32(data);
  final len = data.length;
  out.add([
    for (final v in [crc, len]) ...[
      v & 0xff,
      (v >> 8) & 0xff,
      (v >> 16) & 0xff,
      (v >> 24) & 0xff,
    ],
  ]);
  return out.takeBytes();
}
