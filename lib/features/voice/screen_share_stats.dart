// 画面共有の送信統計（実際に使われたエンコーダー・コーデック・送信解像度など）。
//
// libwebrtc の `RTCRtpSender.getStats()` の結果から、表示と送信解像度の調整に
// 必要な値だけを取り出す。UI から切り離した純粋な Dart として保つ。

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:meta/meta.dart';

import 'broadcast_settings.dart';

/// 画質が制限されている理由（`outbound-rtp.qualityLimitationReason`）。
enum ScreenShareQualityLimitation {
  none,
  bandwidth,
  cpu,
  other;

  static ScreenShareQualityLimitation? fromStats(String? value) =>
      switch (value) {
        'none' => ScreenShareQualityLimitation.none,
        'bandwidth' => ScreenShareQualityLimitation.bandwidth,
        'cpu' => ScreenShareQualityLimitation.cpu,
        'other' => ScreenShareQualityLimitation.other,
        _ => null,
      };
}

/// 送信統計 1 回分のうち、画面共有の表示・調整に使う値。
@immutable
class ScreenShareStatsSample {
  const ScreenShareStatsSample({
    required this.timestampMs,
    this.bytesSent,
    this.encoderImplementation,
    this.powerEfficientEncoder,
    this.codecMimeType,
    this.frameWidth,
    this.frameHeight,
    this.framesPerSecond,
    this.sourceWidth,
    this.sourceHeight,
    this.qualityLimitation,
  });

  /// 統計を取得した時刻（ミリ秒、単調増加の時計）。
  ///
  /// 統計自体の `timestamp` はプラットフォームによって単位が違う（デスクトップは
  /// マイクロ秒、Web はミリ秒）ため、ビットレートの計算には取得側で測った時刻を使う。
  final double timestampMs;

  /// それまでに送ったバイト数（ビットレートの計算用）。
  final int? bytesSent;

  /// libwebrtc が報告するエンコーダーの実装名（`libvpx` など）。
  final String? encoderImplementation;

  /// 省電力（ハードウェア）エンコーダーかどうか。報告されないときは null。
  final bool? powerEfficientEncoder;

  /// 送信しているコーデック（`video/VP8` など）。
  final String? codecMimeType;

  /// 送信している映像の幅・高さ。
  final int? frameWidth;
  final int? frameHeight;

  /// 送信しているフレームレート。
  final double? framesPerSecond;

  /// キャプチャした元の映像の幅・高さ（`media-source`）。
  ///
  /// デスクトップの libwebrtc では報告されないことがある。その場合は送信側が
  /// 送信解像度と縮小倍率から推定した値を [withSource] で入れる。
  final int? sourceWidth;
  final int? sourceHeight;

  final ScreenShareQualityLimitation? qualityLimitation;

  /// 元の映像の寸法だけを差し替えた複製。
  ScreenShareStatsSample withSource(int width, int height) =>
      ScreenShareStatsSample(
        timestampMs: timestampMs,
        bytesSent: bytesSent,
        encoderImplementation: encoderImplementation,
        powerEfficientEncoder: powerEfficientEncoder,
        codecMimeType: codecMimeType,
        frameWidth: frameWidth,
        frameHeight: frameHeight,
        framesPerSecond: framesPerSecond,
        sourceWidth: width,
        sourceHeight: height,
        qualityLimitation: qualityLimitation,
      );

  /// 送信しているコーデック。不明なら null。
  ScreenShareCodec? get codec => ScreenShareCodec.fromMimeType(codecMimeType);
}

/// 表示用の送信統計（ビットレートは直前のサンプルとの差から求める）。
@immutable
class ScreenShareSendStats {
  const ScreenShareSendStats({required this.sample, this.bitrateBps});

  final ScreenShareStatsSample sample;

  /// 送信ビットレート（bps）。直前のサンプルが無いときは null。
  final int? bitrateBps;

  /// [current] と直前の [previous] から表示用の統計を作る。
  factory ScreenShareSendStats.from(
    ScreenShareStatsSample current,
    ScreenShareStatsSample? previous,
  ) {
    int? bitrate;
    final bytes = current.bytesSent;
    final prevBytes = previous?.bytesSent;
    if (previous != null && bytes != null && prevBytes != null) {
      final elapsedMs = current.timestampMs - previous.timestampMs;
      if (elapsedMs > 0 && bytes >= prevBytes) {
        bitrate = ((bytes - prevBytes) * 8 * 1000 / elapsedMs).round();
      }
    }
    return ScreenShareSendStats(sample: current, bitrateBps: bitrate);
  }
}

int? _intOf(Object? v) => switch (v) {
  final int i => i,
  final double d => d.round(),
  final String s => int.tryParse(s) ?? double.tryParse(s)?.round(),
  _ => null,
};

double? _doubleOf(Object? v) => switch (v) {
  final num n => n.toDouble(),
  final String s => double.tryParse(s),
  _ => null,
};

String? _stringOf(Object? v) => v is String && v.isNotEmpty ? v : null;

bool? _boolOf(Object? v) => switch (v) {
  final bool b => b,
  'true' => true,
  'false' => false,
  _ => null,
};

/// `RTCRtpSender.getStats()` の結果から画面共有の送信統計を取り出す。
///
/// 映像の `outbound-rtp` が無ければ null。複数ある場合は、送信バイト数の多いものを
/// 主な送信とみなす。
/// コーデックと元の映像の寸法は、`outbound-rtp` が参照する `codec` /
/// `media-source` から引く。
ScreenShareStatsSample? parseScreenShareSenderStats(
  List<rtc.StatsReport> reports, {
  required double timestampMs,
}) {
  final byId = {for (final r in reports) r.id: r};
  rtc.StatsReport? outbound;
  for (final r in reports) {
    if (r.type != 'outbound-rtp') continue;
    final kind = r.values['kind'] ?? r.values['mediaType'];
    if (kind != null && kind != 'video') continue;
    if (outbound == null ||
        (_intOf(r.values['bytesSent']) ?? 0) >
            (_intOf(outbound.values['bytesSent']) ?? 0)) {
      outbound = r;
    }
  }
  if (outbound == null) return null;
  final v = outbound.values;
  final codec = byId[_stringOf(v['codecId'])];
  var source = byId[_stringOf(v['mediaSourceId'])];
  // mediaSourceId を返さない実装もあるので、映像の media-source が 1 つならそれを使う。
  if (source == null) {
    final sources = [
      for (final r in reports)
        if (r.type == 'media-source' && r.values['kind'] != 'audio') r,
    ];
    if (sources.length == 1) source = sources.single;
  }
  return ScreenShareStatsSample(
    timestampMs: timestampMs,
    bytesSent: _intOf(v['bytesSent']),
    encoderImplementation: _stringOf(v['encoderImplementation']),
    powerEfficientEncoder: _boolOf(v['powerEfficientEncoder']),
    codecMimeType: _stringOf(codec?.values['mimeType']),
    frameWidth: _intOf(v['frameWidth']),
    frameHeight: _intOf(v['frameHeight']),
    framesPerSecond: _doubleOf(v['framesPerSecond']),
    sourceWidth: _intOf(source?.values['width']),
    sourceHeight: _intOf(source?.values['height']),
    qualityLimitation: ScreenShareQualityLimitation.fromStats(
      _stringOf(v['qualityLimitationReason']),
    ),
  );
}
