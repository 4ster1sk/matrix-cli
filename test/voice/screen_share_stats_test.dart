// 画面共有の送信統計の読み取り（parseScreenShareSenderStats / ScreenShareSendStats）のテスト。

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:matrix_voice/features/voice/broadcast_settings.dart';
import 'package:matrix_voice/features/voice/screen_share_stats.dart';

void main() {
  group('parseScreenShareSenderStats', () {
    test('outbound-rtp と参照先の codec / media-source から値を取り出す', () {
      final sample = parseScreenShareSenderStats([
        rtc.StatsReport('OT1', 'outbound-rtp', 123456789, {
          'kind': 'video',
          'bytesSent': 5000,
          'codecId': 'C1',
          'mediaSourceId': 'S1',
          'encoderImplementation': 'libvpx',
          'powerEfficientEncoder': false,
          'frameWidth': 1920,
          'frameHeight': 1080,
          'framesPerSecond': 29.7,
          'qualityLimitationReason': 'bandwidth',
        }),
        rtc.StatsReport('C1', 'codec', 0, {'mimeType': 'video/VP9'}),
        rtc.StatsReport('S1', 'media-source', 0, {
          'kind': 'video',
          'width': 3840,
          'height': 2160,
        }),
      ], timestampMs: 1000);

      expect(sample, isNotNull);
      expect(sample!.timestampMs, 1000);
      expect(sample.bytesSent, 5000);
      expect(sample.encoderImplementation, 'libvpx');
      expect(sample.powerEfficientEncoder, isFalse);
      expect(sample.codecMimeType, 'video/VP9');
      expect(sample.codec, ScreenShareCodec.vp9);
      expect(sample.frameWidth, 1920);
      expect(sample.frameHeight, 1080);
      expect(sample.framesPerSecond, closeTo(29.7, 1e-9));
      expect(sample.sourceWidth, 3840);
      expect(sample.sourceHeight, 2160);
      expect(sample.qualityLimitation, ScreenShareQualityLimitation.bandwidth);
    });

    test('映像の outbound-rtp が無ければ null', () {
      expect(
        parseScreenShareSenderStats([
          rtc.StatsReport('OA', 'outbound-rtp', 0, {'kind': 'audio'}),
          rtc.StatsReport('C1', 'codec', 0, {'mimeType': 'audio/opus'}),
        ], timestampMs: 0),
        isNull,
      );
      expect(parseScreenShareSenderStats([], timestampMs: 0), isNull);
    });

    test('mediaSourceId が無くても映像の media-source が 1 つならそれを使う', () {
      final sample = parseScreenShareSenderStats([
        rtc.StatsReport('OT1', 'outbound-rtp', 0, {'kind': 'video'}),
        rtc.StatsReport('SA', 'media-source', 0, {'kind': 'audio'}),
        rtc.StatsReport('SV', 'media-source', 0, {
          'kind': 'video',
          'width': 2560,
          'height': 1440,
        }),
      ], timestampMs: 0);
      expect(sample!.sourceWidth, 2560);
      expect(sample.sourceHeight, 1440);
    });

    test('outbound-rtp が複数あれば送信バイト数の多いものを使う', () {
      final sample = parseScreenShareSenderStats([
        rtc.StatsReport('OT1', 'outbound-rtp', 0, {
          'kind': 'video',
          'bytesSent': 10,
          'encoderImplementation': 'small',
        }),
        rtc.StatsReport('OT2', 'outbound-rtp', 0, {
          'kind': 'video',
          'bytesSent': 9000,
          'encoderImplementation': 'big',
        }),
      ], timestampMs: 0);
      expect(sample!.encoderImplementation, 'big');
    });

    test('型の違う値（文字列の数値など）も読み、読めないものは null', () {
      final sample = parseScreenShareSenderStats([
        rtc.StatsReport('OT1', 'outbound-rtp', 0, {
          'kind': 'video',
          'bytesSent': '1234',
          'frameWidth': 1280.0,
          'framesPerSecond': '30',
          'powerEfficientEncoder': 'true',
          'encoderImplementation': '',
          'qualityLimitationReason': 'unknown-reason',
        }),
      ], timestampMs: 0);
      expect(sample!.bytesSent, 1234);
      expect(sample.frameWidth, 1280);
      expect(sample.framesPerSecond, 30.0);
      expect(sample.powerEfficientEncoder, isTrue);
      expect(sample.encoderImplementation, isNull);
      expect(sample.qualityLimitation, isNull);
    });
  });

  group('ScreenShareSendStats.from', () {
    ScreenShareStatsSample sample(double t, int? bytes) =>
        ScreenShareStatsSample(timestampMs: t, bytesSent: bytes);

    test('直前のサンプルとの差からビットレートを求める', () {
      final stats = ScreenShareSendStats.from(
        sample(3000, 1000000),
        sample(1000, 500000),
      );
      // 500000 バイト / 2 秒 = 2 Mbps。
      expect(stats.bitrateBps, 2000000);
    });

    test('直前が無い・時間が進んでいない・バイト数が減ったときは null', () {
      expect(
        ScreenShareSendStats.from(sample(1000, 10), null).bitrateBps,
        isNull,
      );
      expect(
        ScreenShareSendStats.from(sample(1000, 10), sample(1000, 5)).bitrateBps,
        isNull,
      );
      expect(
        ScreenShareSendStats.from(sample(2000, 5), sample(1000, 10)).bitrateBps,
        isNull,
      );
    });
  });
}
