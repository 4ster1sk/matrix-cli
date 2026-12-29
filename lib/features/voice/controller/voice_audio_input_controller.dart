// 入力デバイスの解決と適用（Android の OS 既定復帰を含む）。

import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../../core/logging.dart';
import '../audio_backend.dart';

// コンストラクタの引数名を読みやすい公開名に保つため、private フィールドへの
// 代入には initializing formal を使わない。
// ignore_for_file: prefer_initializing_formals

/// マイク入力デバイスの選択をプラットフォームごとに適用する。
///
/// Android は通話中・未通話（マイクテスト中）を問わず、WebRTC ネイティブ側の
/// 入力デバイス選択 API を常に呼ぶ。空文字を渡すと OS 既定の入力へ戻る。
/// それ以外のプラットフォームでは、通話中のルームに対して明示デバイスを選ぶ。
/// 失敗しても例外は投げず、ログを残して何もしない。
class VoiceAudioInputController {
  VoiceAudioInputController({
    required Future<lk.MediaDevice?> Function(String id, {required bool input})
    findDevice,
    Future<void> Function(String deviceId)? selectNativeInput,
    Future<void> Function(lk.Room room, lk.MediaDevice device)? selectRoom,
    bool? isAndroid,
    bool Function()? isAudioBackendAvailable,
  }) : _findDevice = findDevice,
       _selectNativeInput = selectNativeInput ?? rtc.Helper.selectAudioInput,
       _selectRoom =
           selectRoom ?? ((room, device) => room.setAudioInputDevice(device)),
       _isAndroid = isAndroid,
       _isAudioBackendAvailable =
           isAudioBackendAvailable ?? (() => audioBackendAvailable);

  final Future<lk.MediaDevice?> Function(String id, {required bool input})
  _findDevice;
  final Future<void> Function(String deviceId) _selectNativeInput;
  final Future<void> Function(lk.Room room, lk.MediaDevice device) _selectRoom;
  final bool? _isAndroid;
  final bool Function() _isAudioBackendAvailable;

  bool get _android => _isAndroid ?? (!kIsWeb && Platform.isAndroid);

  /// [inputDeviceId] を適用する。
  ///
  /// Android では [room] の有無にかかわらずネイティブ入力デバイスを切り替える。
  /// [inputDeviceId] が null のときは空文字を渡して OS 既定入力へ復帰する。
  /// それ以外では [room] と [inputDeviceId] が揃っているときだけルームへ適用する。
  /// [isCancelled] が true を返した場合は適用しない（退出・再接続中の競合防止）。
  Future<void> apply({
    required String? inputDeviceId,
    lk.Room? room,
    bool Function()? isCancelled,
  }) async {
    if (!_isAudioBackendAvailable()) return;
    if (isCancelled?.call() ?? false) return;
    if (_android) {
      try {
        await _selectNativeInput(inputDeviceId ?? '');
      } on Object catch (e, s) {
        log('voice').warning('Android の入力デバイス切替に失敗しました', e, s);
      }
      return;
    }
    if (room == null || inputDeviceId == null) return;
    try {
      final device = await _findDevice(inputDeviceId, input: true);
      if (isCancelled?.call() ?? false) return;
      if (device == null) {
        log('voice').warning('設定済みの入力デバイスが見つかりません: $inputDeviceId');
        return;
      }
      await _selectRoom(room, device);
    } on Object catch (e, s) {
      log('voice').warning('入力デバイスの選択に失敗しました', e, s);
    }
  }
}
