part of 'image_metadata_sanitizer.dart';

// ---- WebP ----

class _WebpChunk {
  const _WebpChunk(
    this.fourcc,
    this.start,
    this.end,
    this.dataStart,
    this.dataEnd,
  );

  final String fourcc;
  final int start;
  final int end;
  final int dataStart;
  final int dataEnd;
}

List<_WebpChunk> _parseWebpChunks(Uint8List bytes) {
  if (bytes.length < 12) throw const FormatException('truncated WebP');
  final riffSize = _readU32LE(bytes, 4);
  if (riffSize < 4 || riffSize > bytes.length - 8) {
    throw const FormatException('invalid RIFF size');
  }
  final end = 8 + riffSize;
  final chunks = <_WebpChunk>[];
  var pos = 12;
  while (pos < end) {
    if (pos + 8 > end) throw const FormatException('truncated WebP chunk');
    final fourcc = _ascii(bytes, pos, pos + 4);
    if (fourcc == null) throw const FormatException('invalid WebP chunk');
    final size = _readU32LE(bytes, pos + 4);
    final dataStart = pos + 8;
    final dataEnd = dataStart + size;
    final paddedEnd = dataEnd + (size & 1);
    if (dataEnd > end || paddedEnd > end) {
      throw const FormatException('invalid WebP chunk size');
    }
    chunks.add(_WebpChunk(fourcc, pos, paddedEnd, dataStart, dataEnd));
    pos = paddedEnd;
  }
  if (pos != end) throw const FormatException('invalid WebP layout');
  return chunks;
}

Uint8List _sanitizeWebp(Uint8List bytes) {
  final chunks = _parseWebpChunks(bytes);
  int? orientation;
  var hasValidVp8x = false;
  for (final chunk in chunks) {
    if (chunk.fourcc == 'VP8X' && chunk.dataEnd - chunk.dataStart == 10) {
      hasValidVp8x = true;
    }
    if (chunk.fourcc == 'EXIF') {
      final payload = Uint8List.sublistView(
        bytes,
        chunk.dataStart,
        chunk.dataEnd,
      );
      final found = _readOrientationFromExifPayload(payload);
      if (found != null) orientation ??= found;
    }
  }
  final keepExif = _isRotationOrientation(orientation);
  // VP8X が無い・不正長の非標準 WebP には EXIF を付与しない。
  final writeExif = keepExif && hasValidVp8x;

  final body = BytesBuilder(copy: false)
    ..add(const [0x57, 0x45, 0x42, 0x50]); // 'WEBP'
  for (final chunk in chunks) {
    if (chunk.fourcc == 'EXIF' || chunk.fourcc == 'XMP ') continue;
    if (chunk.fourcc == 'VP8X') {
      final payload = Uint8List.fromList(
        Uint8List.sublistView(bytes, chunk.dataStart, chunk.dataEnd),
      );
      if (payload.length == 10) {
        var flags = payload[0] & ~0x04; // XMP フラグをクリア
        if (writeExif) {
          flags |= 0x08;
        } else {
          flags &= ~0x08;
        }
        payload[0] = flags;
      } else if (payload.isNotEmpty) {
        // 不正長でもメタデータが残ったと解釈されないよう EXIF/XMP フラグは落とす。
        payload[0] = payload[0] & ~0x0C;
      }
      final header = Uint8List(8);
      header.setRange(0, 4, const [0x56, 0x50, 0x38, 0x58]); // VP8X
      _writeU32LE(header, 4, payload.length);
      body
        ..add(header)
        ..add(payload);
      if ((payload.length & 1) != 0) body.addByte(0);
      continue;
    }
    body.add(Uint8List.sublistView(bytes, chunk.start, chunk.end));
  }
  if (writeExif) {
    final tiff = _buildMinimalOrientationTiff(orientation!);
    final header = Uint8List(8);
    header.setRange(0, 4, const [0x45, 0x58, 0x49, 0x46]); // EXIF
    _writeU32LE(header, 4, tiff.length);
    body
      ..add(header)
      ..add(tiff);
  }
  final bodyBytes = body.toBytes();
  final out = Uint8List(8 + bodyBytes.length);
  out.setRange(0, 4, const [0x52, 0x49, 0x46, 0x46]); // RIFF
  _writeU32LE(out, 4, bodyBytes.length);
  out.setRange(8, out.length, bodyBytes);
  return out;
}
