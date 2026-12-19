// Android / iOS の OS 機能で HEIC を JPEG に変換するためのプラットフォーム連携。

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logging.dart';

/// HEIC のバイト列を JPEG に変換する関数の型。
///
/// 変換できない環境（PC や変換失敗時）では `null` を返す。
typedef HeicToJpegConverter = Future<Uint8List?> Function(
  Uint8List bytes, {
  int quality,
});

const _imageChannel = MethodChannel('com.tomadoi.app.sardry/image');

/// OS 標準の画像デコーダで HEIC を JPEG に変換する。
///
/// Android / iOS 以外では即座に `null` を返す。ネイティブ側が未実装の
/// プラットフォームや変換失敗時もログを出して `null` にフォールバックする。
Future<Uint8List?> convertHeicToJpegWithOs(
  Uint8List bytes, {
  int quality = 90,
}) async {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  try {
    final result = await _imageChannel.invokeMethod<Uint8List>(
      'convertHeicToJpeg',
      {'bytes': bytes, 'quality': quality},
    );
    if (result == null || result.isEmpty) return null;
    return result;
  } on MissingPluginException catch (e, s) {
    log('chat').warning('HEIC 変換プラグインが利用できません', e, s);
    return null;
  } on Object catch (e, s) {
    log('chat').warning('HEIC 変換に失敗しました', e, s);
    return null;
  }
}

/// テストで差し替え可能な HEIC コンバータ。
final heicConverterProvider = Provider<HeicToJpegConverter>(
  (ref) => convertHeicToJpegWithOs,
);
