part of 'image_metadata_sanitizer.dart';

// ---- PNG ----

const _pngSignature = _pngMagic;

Uint8List _minimalPngExifChunk(int orientation) {
  final tiff = _buildMinimalOrientationTiff(orientation);
  final chunk = Uint8List(4 + 4 + tiff.length + 4);
  _writeU32BE(chunk, 0, tiff.length);
  chunk[4] = 0x65; // e
  chunk[5] = 0x58; // X
  chunk[6] = 0x49; // I
  chunk[7] = 0x66; // f
  chunk.setRange(8, 8 + tiff.length, tiff);
  final crc = _crc32(Uint8List.sublistView(chunk, 4, 8 + tiff.length));
  _writeU32BE(chunk, 8 + tiff.length, crc);
  return chunk;
}

int? _scanPngOrientation(Uint8List bytes) {
  var pos = 8;
  int? orientation;
  var sawIend = false;
  while (pos < bytes.length) {
    if (pos + 12 > bytes.length) {
      throw const FormatException('truncated PNG chunk');
    }
    final length = _readU32BE(bytes, pos);
    if (length > bytes.length - pos - 12) {
      throw const FormatException('invalid PNG chunk length');
    }
    final type = _ascii(bytes, pos + 4, pos + 8);
    final dataStart = pos + 8;
    final dataEnd = dataStart + length;
    if (type == 'eXIf') {
      final data = Uint8List.sublistView(bytes, dataStart, dataEnd);
      final found = _readOrientationFromExifPayload(data);
      if (found != null) orientation = found;
    }
    pos = dataEnd + 4; // CRC
    if (type == 'IEND') {
      sawIend = true;
      break;
    }
  }
  if (!sawIend) throw const FormatException('missing PNG IEND');
  return orientation;
}

Uint8List _sanitizePng(Uint8List bytes) {
  if (bytes.length < 8) return bytes;
  final orientation = _scanPngOrientation(bytes);
  final keepExif = _isRotationOrientation(orientation);

  final out = BytesBuilder(copy: false)..add(_pngSignature);
  var pos = 8;
  var inserted = false;
  while (pos < bytes.length) {
    final length = _readU32BE(bytes, pos);
    final dataEnd = pos + 8 + length;
    final chunkEnd = dataEnd + 4;
    final type = _ascii(bytes, pos + 4, pos + 8);
    var keep = true;
    switch (type) {
      case 'eXIf':
      case 'tEXt':
      case 'zTXt':
      case 'iTXt':
      case 'tIME':
        keep = false;
      default:
        keep = true;
    }
    if (keep) {
      out.add(Uint8List.sublistView(bytes, pos, chunkEnd));
      if (type == 'IHDR' && keepExif && !inserted) {
        out.add(_minimalPngExifChunk(orientation!));
        inserted = true;
      }
    }
    pos = chunkEnd;
    if (type == 'IEND') {
      if (pos < bytes.length) {
        out.add(Uint8List.sublistView(bytes, pos));
      }
      break;
    }
  }
  return out.toBytes();
}
