// 音声設定のモデルと永続化。

import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_models.dart';

@immutable
class AudioSettings {
  const AudioSettings({
    this.inputDeviceId,
    this.outputDeviceId,
    this.inputMode = VoiceInputMode.vad,
    this.vadThresholdDb = -42,
    this.pttKey = 'altRight',
    this.noiseSuppression = true,
    this.echoCancellation = true,
    this.autoGainControl = true,
  });

  /// null はシステムの既定デバイス。
  final String? inputDeviceId;
  final String? outputDeviceId;
  final VoiceInputMode inputMode;

  /// VAD ゲートのしきい値（dBFS）。これを下回る入力は送信しない。
  final double vadThresholdDb;

  /// PTT に割り当てたキー（hotkey_manager の PhysicalKeyboardKey の debugName を
  /// lowerCamelCase にしたもの。例: altRight, keyV）。
  final String pttKey;

  final bool noiseSuppression;
  final bool echoCancellation;
  final bool autoGainControl;

  AudioSettings copyWith({
    String? inputDeviceId,
    bool clearInputDevice = false,
    String? outputDeviceId,
    bool clearOutputDevice = false,
    VoiceInputMode? inputMode,
    double? vadThresholdDb,
    String? pttKey,
    bool? noiseSuppression,
    bool? echoCancellation,
    bool? autoGainControl,
  }) =>
      AudioSettings(
        inputDeviceId:
            clearInputDevice ? null : (inputDeviceId ?? this.inputDeviceId),
        outputDeviceId:
            clearOutputDevice ? null : (outputDeviceId ?? this.outputDeviceId),
        inputMode: inputMode ?? this.inputMode,
        vadThresholdDb: vadThresholdDb ?? this.vadThresholdDb,
        pttKey: pttKey ?? this.pttKey,
        noiseSuppression: noiseSuppression ?? this.noiseSuppression,
        echoCancellation: echoCancellation ?? this.echoCancellation,
        autoGainControl: autoGainControl ?? this.autoGainControl,
      );

  Map<String, Object?> toJson() => {
        'inputDeviceId': inputDeviceId,
        'outputDeviceId': outputDeviceId,
        'inputMode': inputMode.name,
        'vadThresholdDb': vadThresholdDb,
        'pttKey': pttKey,
        'noiseSuppression': noiseSuppression,
        'echoCancellation': echoCancellation,
        'autoGainControl': autoGainControl,
      };

  factory AudioSettings.fromJson(Map<String, Object?> json) {
    const d = AudioSettings();
    return AudioSettings(
      inputDeviceId: json['inputDeviceId'] as String?,
      outputDeviceId: json['outputDeviceId'] as String?,
      inputMode: VoiceInputMode.values.firstWhere(
        (m) => m.name == json['inputMode'],
        orElse: () => d.inputMode,
      ),
      vadThresholdDb:
          (json['vadThresholdDb'] as num?)?.toDouble() ?? d.vadThresholdDb,
      pttKey: json['pttKey'] as String? ?? d.pttKey,
      noiseSuppression: json['noiseSuppression'] as bool? ?? d.noiseSuppression,
      echoCancellation: json['echoCancellation'] as bool? ?? d.echoCancellation,
      autoGainControl: json['autoGainControl'] as bool? ?? d.autoGainControl,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioSettings &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// [AudioSettings] を shared_preferences に保存する。
class AudioSettingsStore {
  static const _key = 'audio_settings.v1';

  Future<AudioSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const AudioSettings();
    try {
      return AudioSettings.fromJson(
          (jsonDecode(raw) as Map).cast<String, Object?>());
    } on FormatException {
      return const AudioSettings();
    }
  }

  Future<void> save(AudioSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(settings.toJson()));
  }
}
