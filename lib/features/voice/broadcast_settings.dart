// 配信設定のモデルと永続化。
//
// カメラ配信の有効な向き・初期向きを保持する。将来の画面共有の設定もここへ追加する。

import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging.dart';
import 'voice_models.dart';

@immutable
class BroadcastSettings {
  const BroadcastSettings({
    this.backCameraEnabled = true,
    this.frontCameraEnabled = true,
    this.defaultCameraFacing = VoiceCameraFacing.back,
  });

  /// リアカメラ（背面カメラ）での配信を許可するか。
  final bool backCameraEnabled;

  /// フロントカメラ（前面カメラ）での配信を許可するか。
  final bool frontCameraEnabled;

  /// カメラ配信開始時の初期カメラ向き。
  final VoiceCameraFacing defaultCameraFacing;

  /// [facing] のカメラが設定で有効になっているか。
  bool isCameraFacingEnabled(VoiceCameraFacing facing) => switch (facing) {
    VoiceCameraFacing.back => backCameraEnabled,
    VoiceCameraFacing.front => frontCameraEnabled,
  };

  /// 有効なカメラが 1 つでもあるか。
  bool get anyCameraEnabled => backCameraEnabled || frontCameraEnabled;

  /// 通話中にカメラを切り替えられるか（両方のカメラが有効か）。
  bool get canSwitchCamera => backCameraEnabled && frontCameraEnabled;

  /// 有効なカメラを考慮した実効の初期カメラ向き。両方無効なら null。
  VoiceCameraFacing? get effectiveDefaultCameraFacing {
    if (isCameraFacingEnabled(defaultCameraFacing)) return defaultCameraFacing;
    if (backCameraEnabled) return VoiceCameraFacing.back;
    if (frontCameraEnabled) return VoiceCameraFacing.front;
    return null;
  }

  BroadcastSettings copyWith({
    bool? backCameraEnabled,
    bool? frontCameraEnabled,
    VoiceCameraFacing? defaultCameraFacing,
  }) {
    final back = backCameraEnabled ?? this.backCameraEnabled;
    final front = frontCameraEnabled ?? this.frontCameraEnabled;
    final facing = _normalizeCameraFacing(
      defaultCameraFacing ?? this.defaultCameraFacing,
      backEnabled: back,
      frontEnabled: front,
    );
    return BroadcastSettings(
      backCameraEnabled: back,
      frontCameraEnabled: front,
      defaultCameraFacing: facing,
    );
  }

  /// 無効な向きが初期カメラ向きに残らないよう、有効な側へ寄せる。
  ///
  /// 両方無効のときは選択状態を保持する（UI 側で「選択なし」として表示する）。
  static VoiceCameraFacing _normalizeCameraFacing(
    VoiceCameraFacing facing, {
    required bool backEnabled,
    required bool frontEnabled,
  }) {
    if (facing == VoiceCameraFacing.back && !backEnabled) {
      return frontEnabled ? VoiceCameraFacing.front : facing;
    }
    if (facing == VoiceCameraFacing.front && !frontEnabled) {
      return backEnabled ? VoiceCameraFacing.back : facing;
    }
    return facing;
  }

  Map<String, Object?> toJson() => {
    'backCameraEnabled': backCameraEnabled,
    'frontCameraEnabled': frontCameraEnabled,
    'defaultCameraFacing': defaultCameraFacing.name,
  };

  /// 保存済み JSON から復元する。型が合わないフィールドは例外にせず既定値を使う。
  factory BroadcastSettings.fromJson(Map<String, Object?> json) {
    const d = BroadcastSettings();
    T? field<T>(String key) {
      final v = json[key];
      if (v == null || v is T) return v as T?;
      log('voice').fine('配信設定の $key の型が不正なため既定値を使います: ${v.runtimeType}');
      return null;
    }

    final backCameraEnabled =
        field<bool>('backCameraEnabled') ?? d.backCameraEnabled;
    final frontCameraEnabled =
        field<bool>('frontCameraEnabled') ?? d.frontCameraEnabled;
    final defaultCameraFacing = _normalizeCameraFacing(
      VoiceCameraFacing.values.firstWhere(
        (f) => f.name == json['defaultCameraFacing'],
        orElse: () => d.defaultCameraFacing,
      ),
      backEnabled: backCameraEnabled,
      frontEnabled: frontCameraEnabled,
    );
    return BroadcastSettings(
      backCameraEnabled: backCameraEnabled,
      frontCameraEnabled: frontCameraEnabled,
      defaultCameraFacing: defaultCameraFacing,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BroadcastSettings &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// [BroadcastSettings] を shared_preferences に保存する。
class BroadcastSettingsStore {
  static const _key = 'broadcast_settings.v1';

  Future<BroadcastSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const BroadcastSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        log('voice').warning('保存された配信設定が JSON オブジェクトではないため既定値を使います');
        return const BroadcastSettings();
      }
      return BroadcastSettings.fromJson(decoded.cast<String, Object?>());
    } on FormatException catch (e) {
      log('voice').warning('保存された配信設定の JSON が壊れているため既定値を使います', e);
      return const BroadcastSettings();
    }
  }

  Future<void> save(BroadcastSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(settings.toJson()));
  }
}
