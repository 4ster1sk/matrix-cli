// 画像添付時に EXIF / XMP / IPTC / コメント等のメタデータをロスレスで除去する純 Dart モジュール。
//
// 回転情報（EXIF Orientation の 2..8）だけは最小限の EXIF として残し、
// 色再現用の ICC プロファイルやアニメーション用チャンクは保持する。
// Widgets / Material / dart:io には依存しない。

import 'dart:isolate';
import 'dart:typed_data';

part 'image_metadata_sanitizer_jpeg.dart';
part 'image_metadata_sanitizer_png.dart';
part 'image_metadata_sanitizer_webp.dart';

const _jpegMagic = [0xFF, 0xD8, 0xFF];
const _pngMagic = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
const _heicBrands = {
  'heic',
  'heix',
  'hevc',
  'hevx',
  'mif1',
  'msf1',
  'heim',
  'heis',
  'hevm',
  'hevs',
};
const _heicExtensions = ['.heic', '.heif', '.hif'];

/// 先頭が HEIC / HEIF のコンテナ（ISO BMFF の ftyp ブランド）かどうかを判定する。
///
/// JPEG / PNG / WebP / GIF のマジックバイトは即座に `false` とする。
/// マジックバイトで判別できない場合のみ [fileName] の拡張子にフォールバックする。
bool isHeicBytes(Uint8List bytes, {String? fileName}) {
  if (_hasPrefix(bytes, _jpegMagic) ||
      _hasPrefix(bytes, _pngMagic) ||
      _hasPrefix(bytes, const [0x47, 0x49, 0x46, 0x38]) ||
      _isWebp(bytes)) {
    return false;
  }
  final ftypResult = _isHeicFtyp(bytes);
  if (ftypResult != null) return ftypResult;
  if (fileName == null) return false;
  final lower = fileName.toLowerCase();
  return _heicExtensions.any(lower.endsWith);
}

/// ファイル名の末尾の拡張子を `.jpg` に置き換える。拡張子が無ければ付与する。
String replaceExtensionWithJpg(String fileName) {
  final slash = fileName.lastIndexOf(RegExp(r'[/\\]'));
  final dot = fileName.lastIndexOf('.');
  if (dot <= slash + 1) return '$fileName.jpg';
  return '${fileName.substring(0, dot)}.jpg';
}

/// 同期版のメタデータ除去。対応外・破損データは元のバイト列をそのまま返す。
Uint8List stripImageMetadataKeepingOrientation(Uint8List bytes) {
  try {
    if (_hasPrefix(bytes, _jpegMagic)) return _sanitizeJpeg(bytes);
    if (_hasPrefix(bytes, _pngMagic)) return _sanitizePng(bytes);
    if (_isWebp(bytes)) return _sanitizeWebp(bytes);
    return bytes;
  } on Object {
    return bytes;
  }
}

/// 別 isolate でメタデータ除去を実行する非同期ラッパー。
Future<Uint8List> sanitizeImageMetadata(Uint8List bytes) {
  if (!_isSupportedImage(bytes)) return Future.value(bytes);
  return Isolate.run(() => stripImageMetadataKeepingOrientation(bytes));
}

bool _isSupportedImage(Uint8List bytes) =>
    _hasPrefix(bytes, _jpegMagic) ||
    _hasPrefix(bytes, _pngMagic) ||
    _isWebp(bytes);

bool _isWebp(Uint8List bytes) =>
    bytes.length >= 12 &&
    bytes[0] == 0x52 &&
    bytes[1] == 0x49 &&
    bytes[2] == 0x46 &&
    bytes[3] == 0x46 &&
    bytes[8] == 0x57 &&
    bytes[9] == 0x45 &&
    bytes[10] == 0x42 &&
    bytes[11] == 0x50;

bool _hasPrefix(Uint8List bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}

bool _startsWith(Uint8List bytes, List<int> prefix) =>
    _hasPrefix(bytes, prefix);

bool? _isHeicFtyp(Uint8List bytes) {
  if (bytes.length < 12) return null;
  if (bytes[4] != 0x66 ||
      bytes[5] != 0x74 ||
      bytes[6] != 0x79 ||
      bytes[7] != 0x70) {
    return null;
  }
  final boxSize = _readU32BE(bytes, 0);
  if (boxSize != 0 && boxSize < 16) return null;
  final end = boxSize == 0 || boxSize > bytes.length ? bytes.length : boxSize;
  final major = _ascii(bytes, 8, 12);
  if (major == null) return null;
  if (_heicBrands.contains(major)) return true;
  for (var offset = 16; offset + 4 <= end; offset += 4) {
    final brand = _ascii(bytes, offset, offset + 4);
    if (brand != null && _heicBrands.contains(brand)) return true;
  }
  return false;
}

String? _ascii(Uint8List bytes, int start, int end) {
  if (start < 0 || end > bytes.length || start > end) return null;
  final codes = <int>[];
  for (var i = start; i < end; i++) {
    if (bytes[i] < 0x20 || bytes[i] > 0x7E) return null;
    codes.add(bytes[i]);
  }
  return String.fromCharCodes(codes);
}

// ---- 共通バイト操作 ----

int _readU16BE(Uint8List b, int o) => (b[o] << 8) | b[o + 1];

int _readU32BE(Uint8List b, int o) =>
    ((b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3]) & 0xFFFFFFFF;

int _readU32LE(Uint8List b, int o) =>
    (b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24)) & 0xFFFFFFFF;

int _readU16LE(Uint8List b, int o) => b[o] | (b[o + 1] << 8);

void _writeU32BE(Uint8List b, int o, int v) {
  b[o] = (v >> 24) & 0xFF;
  b[o + 1] = (v >> 16) & 0xFF;
  b[o + 2] = (v >> 8) & 0xFF;
  b[o + 3] = v & 0xFF;
}

void _writeU32LE(Uint8List b, int o, int v) {
  b[o] = v & 0xFF;
  b[o + 1] = (v >> 8) & 0xFF;
  b[o + 2] = (v >> 16) & 0xFF;
  b[o + 3] = (v >> 24) & 0xFF;
}

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte & 0xFF;
    for (var i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >> 1) ^ 0xEDB88320;
      } else {
        crc >>= 1;
      }
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

bool _isRotationOrientation(int? orientation) =>
    orientation != null && orientation >= 2 && orientation <= 8;

// ---- EXIF (TIFF) ----

/// 26 バイト固定の最小 EXIF（Big-Endian、IFD0 に Orientation のみ）。
Uint8List _buildMinimalOrientationTiff(int orientation) {
  final out = Uint8List(26);
  out[0] = 0x4D; // 'M'
  out[1] = 0x4D; // 'M'
  out[2] = 0x00;
  out[3] = 0x2A;
  out[4] = 0x00;
  out[5] = 0x00;
  out[6] = 0x00;
  out[7] = 0x08;
  out[8] = 0x00;
  out[9] = 0x01; // IFD0 のエントリ数 = 1
  out[10] = 0x01; // tag 0x0112 (Orientation)
  out[11] = 0x12;
  out[12] = 0x00;
  out[13] = 0x03; // type SHORT
  out[14] = 0x00;
  out[15] = 0x00;
  out[16] = 0x00;
  out[17] = 0x01; // count = 1
  out[18] = 0x00;
  out[19] = orientation & 0xFF;
  return out;
}

/// TIFF ヘッダから IFD0 の Orientation タグを安全に読み取る。
///
/// Big-Endian (`MM`) / Little-Endian (`II`) の両対応。境界外や不正値は `null`。
int? _readOrientationFromTiff(Uint8List data) {
  if (data.length < 8) return null;
  final bool bigEndian;
  if (data[0] == 0x4D && data[1] == 0x4D) {
    bigEndian = true;
  } else if (data[0] == 0x49 && data[1] == 0x49) {
    bigEndian = false;
  } else {
    return null;
  }
  int u16(int o) => bigEndian ? _readU16BE(data, o) : _readU16LE(data, o);
  int u32(int o) => bigEndian ? _readU32BE(data, o) : _readU32LE(data, o);

  if (u16(2) != 42) return null;
  final ifdOffset = u32(4);
  if (ifdOffset < 0 || ifdOffset + 2 > data.length) return null;
  final count = u16(ifdOffset);
  var entryOffset = ifdOffset + 2;
  for (var i = 0; i < count; i++) {
    if (entryOffset + 12 > data.length) return null;
    final tag = u16(entryOffset);
    if (tag == 0x0112) {
      final type = u16(entryOffset + 2);
      final valueCount = u32(entryOffset + 4);
      if (type != 3 || valueCount < 1) return null;
      return u16(entryOffset + 8);
    }
    entryOffset += 12;
  }
  return null;
}

/// `Exif\0\0` プレフィックスの有無を許容して TIFF 部分から Orientation を読む。
int? _readOrientationFromExifPayload(Uint8List payload) {
  const exifPrefix = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00];
  if (_startsWith(payload, exifPrefix)) {
    if (payload.length <= exifPrefix.length) return null;
    return _readOrientationFromTiff(
      Uint8List.sublistView(payload, exifPrefix.length),
    );
  }
  return _readOrientationFromTiff(payload);
}
