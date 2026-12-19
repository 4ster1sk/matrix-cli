part of 'image_metadata_sanitizer.dart';

// ---- JPEG ----

bool _isStandaloneJpegMarker(int marker) =>
    marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) || marker == 0xD8;

/// JPEG のセグメントを走査して Orientation を取得し、構造の妥当性も確認する。
int? _scanJpegOrientation(Uint8List bytes) {
  var pos = 2;
  int? orientation;
  var reachedEnd = false;
  while (pos < bytes.length) {
    if (bytes[pos] != 0xFF) throw const FormatException('invalid JPEG marker');
    while (pos < bytes.length && bytes[pos] == 0xFF) {
      pos++;
    }
    if (pos >= bytes.length) throw const FormatException('truncated JPEG');
    final marker = bytes[pos++];
    if (marker == 0x00) throw const FormatException('invalid JPEG marker');
    if (marker == 0xD9) {
      reachedEnd = true;
      break;
    }
    if (marker == 0xDA) {
      reachedEnd = true;
      break;
    }
    if (_isStandaloneJpegMarker(marker)) continue;
    if (pos + 2 > bytes.length) throw const FormatException('truncated JPEG');
    final segmentLength = _readU16BE(bytes, pos);
    if (segmentLength < 2 || pos + segmentLength > bytes.length) {
      throw const FormatException('invalid JPEG segment length');
    }
    final payloadStart = pos + 2;
    final payloadEnd = pos + segmentLength;
    if (marker == 0xE1) {
      final payload = Uint8List.sublistView(bytes, payloadStart, payloadEnd);
      if (_startsWith(payload, const [0x45, 0x78, 0x69, 0x66, 0, 0])) {
        final found = _readOrientationFromExifPayload(payload);
        if (found != null) orientation = found;
      }
    }
    pos = payloadEnd;
  }
  if (!reachedEnd) throw const FormatException('truncated JPEG');
  return orientation;
}

Uint8List _sanitizeJpeg(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return bytes;
  final orientation = _scanJpegOrientation(bytes);
  final keepExif = _isRotationOrientation(orientation);

  final out = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  // JFIF APP0 が先頭セグメントならその直後、なければ SOI 直後に挿入する。
  var firstIsJfif = false;
  var probe = 2;
  while (probe < bytes.length && bytes[probe] == 0xFF) {
    probe++;
  }
  if (probe + 3 <= bytes.length && bytes[probe] == 0xE0) {
    final segmentLength = _readU16BE(bytes, probe + 1);
    final payloadStart = probe + 3;
    if (segmentLength >= 7 && payloadStart + 5 <= bytes.length) {
      firstIsJfif = _startsWith(
        Uint8List.sublistView(bytes, payloadStart, payloadStart + 5),
        const [0x4A, 0x46, 0x49, 0x46, 0x00],
      );
    }
  }
  var inserted = false;
  if (keepExif && !firstIsJfif) {
    out.add(_minimalJpegExifSegment(orientation!));
    inserted = true;
  }

  var pos = 2;
  while (pos < bytes.length) {
    final markerStart = pos;
    while (pos < bytes.length && bytes[pos] == 0xFF) {
      pos++;
    }
    if (pos >= bytes.length) break;
    final marker = bytes[pos++];
    if (marker == 0xD9) {
      out.add(Uint8List.sublistView(bytes, markerStart));
      break;
    }
    if (marker == 0xDA) {
      out.add(Uint8List.sublistView(bytes, markerStart));
      break;
    }
    if (_isStandaloneJpegMarker(marker)) {
      out.add(Uint8List.sublistView(bytes, markerStart, pos));
      continue;
    }
    final segmentLength = _readU16BE(bytes, pos);
    final segmentEnd = pos + segmentLength;
    final payloadStart = pos + 2;
    final payload = Uint8List.sublistView(bytes, payloadStart, segmentEnd);

    var keep = true;
    switch (marker) {
      case 0xE0: // APP0 (JFIF のみ保持)
        keep = _startsWith(payload, const [0x4A, 0x46, 0x49, 0x46, 0x00]);
      case 0xE1: // APP1 (Exif / XMP 等)
        keep = false;
      case 0xE2: // APP2 (ICC_PROFILE のみ保持)
        keep = _startsWith(payload, const [
          0x49,
          0x43,
          0x43,
          0x5F,
          0x50,
          0x52,
          0x4F,
          0x46,
          0x49,
          0x4C,
          0x45,
          0x00,
        ]);
      case >= 0xE3 && <= 0xED:
        keep = false;
      case 0xEE: // APP14 (Adobe のみ保持)
        keep = _startsWith(payload, const [0x41, 0x64, 0x6F, 0x62, 0x65]);
      case 0xEF: // APP15
        keep = false;
      case 0xFE: // COM
        keep = false;
      default:
        keep = true;
    }
    if (keep) {
      out.add(Uint8List.sublistView(bytes, markerStart, segmentEnd));
      if (marker == 0xE0 && !inserted && keepExif) {
        out.add(_minimalJpegExifSegment(orientation!));
        inserted = true;
      }
    }
    pos = segmentEnd;
  }
  return out.toBytes();
}

Uint8List _minimalJpegExifSegment(int orientation) {
  final tiff = _buildMinimalOrientationTiff(orientation);
  final segment = Uint8List(4 + 6 + tiff.length);
  segment[0] = 0xFF;
  segment[1] = 0xE1;
  segment[2] = 0x00;
  segment[3] = 4 + 6 + tiff.length - 2; // length は自分自身の 2 バイトを含む
  segment.setRange(4, 10, const [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]);
  segment.setRange(10, segment.length, tiff);
  return segment;
}
