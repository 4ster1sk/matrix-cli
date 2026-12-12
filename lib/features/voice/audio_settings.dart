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
    this.noiseSuppressionMode = NoiseSuppressionMode.rnnoise,
    this.inputGainDb = kDefaultMicInputGainDb,
    this.echoCancellation = true,
    this.autoGainControl = true,
    this.joinWithMicMuted = true,
    this.joinWithSpeakerMuted = true,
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

  final NoiseSuppressionMode noiseSuppressionMode;

  /// マイク入力ゲイン（-24.0〜+24.0 dB、0.0 dB = 等倍）。Linux カスタムキャプチャで適用。
  final double inputGainDb;

  final bool echoCancellation;
  final bool autoGainControl;

  /// 部屋に入るときにマイクをミュートにする。
  final bool joinWithMicMuted;

  /// 部屋に入るときにスピーカーをミュートにする。
  final bool joinWithSpeakerMuted;

  /// 後方互換用: ノイズ抑制（RNNoise）が有効かどうか。
  bool get noiseSuppression =>
      noiseSuppressionMode == NoiseSuppressionMode.rnnoise;

  AudioSettings copyWith({
    String? inputDeviceId,
    bool clearInputDevice = false,
    String? outputDeviceId,
    bool clearOutputDevice = false,
    VoiceInputMode? inputMode,
    double? vadThresholdDb,
    String? pttKey,
    NoiseSuppressionMode? noiseSuppressionMode,
    double? inputGainDb,
    bool? echoCancellation,
    bool? autoGainControl,
    bool? joinWithMicMuted,
    bool? joinWithSpeakerMuted,
  }) =>
      AudioSettings(
        inputDeviceId:
            clearInputDevice ? null : (inputDeviceId ?? this.inputDeviceId),
        outputDeviceId:
            clearOutputDevice ? null : (outputDeviceId ?? this.outputDeviceId),
        inputMode: inputMode ?? this.inputMode,
        vadThresholdDb: vadThresholdDb ?? this.vadThresholdDb,
        pttKey: pttKey ?? this.pttKey,
        noiseSuppressionMode: noiseSuppressionMode ?? this.noiseSuppressionMode,
        inputGainDb: inputGainDb != null
            ? clampMicInputGainDb(inputGainDb)
            : this.inputGainDb,
        echoCancellation: echoCancellation ?? this.echoCancellation,
        autoGainControl: autoGainControl ?? this.autoGainControl,
        joinWithMicMuted: joinWithMicMuted ?? this.joinWithMicMuted,
        joinWithSpeakerMuted: joinWithSpeakerMuted ?? this.joinWithSpeakerMuted,
      );

  Map<String, Object?> toJson() => {
        'inputDeviceId': inputDeviceId,
        'outputDeviceId': outputDeviceId,
        'inputMode': inputMode.name,
        'vadThresholdDb': vadThresholdDb,
        'pttKey': pttKey,
        'noiseSuppressionMode': noiseSuppressionMode.name,
        'noiseSuppression': noiseSuppressionMode != NoiseSuppressionMode.off,
        'inputGainDb': inputGainDb,
        'echoCancellation': echoCancellation,
        'autoGainControl': autoGainControl,
        'joinWithMicMuted': joinWithMicMuted,
        'joinWithSpeakerMuted': joinWithSpeakerMuted,
      };

  factory AudioSettings.fromJson(Map<String, Object?> json) {
    const d = AudioSettings();
    final modeName = json['noiseSuppressionMode'] as String?;
    final NoiseSuppressionMode nsMode;
    if (modeName != null) {
      nsMode = modeName == NoiseSuppressionMode.off.name
          ? NoiseSuppressionMode.off
          : NoiseSuppressionMode.rnnoise;
    } else if (json['noiseSuppression'] is bool) {
      nsMode = (json['noiseSuppression'] as bool)
          ? NoiseSuppressionMode.rnnoise
          : NoiseSuppressionMode.off;
    } else {
      nsMode = d.noiseSuppressionMode;
    }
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
      noiseSuppressionMode: nsMode,
      inputGainDb: clampMicInputGainDb(
        (json['inputGainDb'] as num?)?.toDouble() ?? d.inputGainDb,
      ),
      echoCancellation: json['echoCancellation'] as bool? ?? d.echoCancellation,
      autoGainControl: json['autoGainControl'] as bool? ?? d.autoGainControl,
      joinWithMicMuted: json['joinWithMicMuted'] is bool
          ? json['joinWithMicMuted'] as bool
          : d.joinWithMicMuted,
      joinWithSpeakerMuted: json['joinWithSpeakerMuted'] is bool
          ? json['joinWithSpeakerMuted'] as bool
          : d.joinWithSpeakerMuted,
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
