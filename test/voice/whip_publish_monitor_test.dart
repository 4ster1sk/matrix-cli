// WHIP 配信側検査の共有トークン (停止→再開始で古い in-flight 検査を無視する) のテスト。
// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
// ignore: implementation_imports
import 'package:livekit_client/src/core/engine.dart' as lk_engine;
// ignore: implementation_imports
import 'package:livekit_client/src/core/transport.dart' as lk_transport;
import 'package:mocktail/mocktail.dart';
import 'package:sardry/features/voice/whip/whip_models.dart';
import 'package:sardry/features/voice/whip/whip_publish_monitor.dart';

class _MockRoom extends Mock implements lk.Room {}

class _MockEngine extends Mock implements lk_engine.Engine {}

class _MockTransport extends Mock implements lk_transport.Transport {}

class _MockPeerConnection extends Mock implements rtc.RTCPeerConnection {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const webrtcChannel = MethodChannel('FlutterWebRTC.Method');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(webrtcChannel, (call) async {
          if (call.method == 'getRtpReceiverCapabilities' ||
              call.method == 'getRtpSenderCapabilities') {
            return <String, dynamic>{'codecs': <dynamic>[]};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(webrtcChannel, null);
  });

  test('停止と再開始を挟んだ古い in-flight 検査結果は新しい共有へ影響しない', () {
    fakeAsync((async) {
      final room = _MockRoom();
      final engine = _MockEngine();
      final transport = _MockTransport();
      final pc = _MockPeerConnection();
      when(() => room.engine).thenReturn(engine);
      when(() => engine.publisher).thenReturn(transport);
      when(() => engine.enabledPublishCodecs).thenReturn(null);
      when(() => transport.pc).thenReturn(pc);
      when(() => pc.getLocalDescription()).thenAnswer((_) async => null);
      when(() => pc.getRemoteDescription()).thenAnswer((_) async => null);

      final statsCompleters = <Completer<List<rtc.StatsReport>>>[];
      when(() => pc.getStats()).thenAnswer((_) {
        final completer = Completer<List<rtc.StatsReport>>();
        statsCompleters.add(completer);
        return completer.future;
      });

      const sharing = true;
      const codec = WhipVideoCodec.h264;
      var stopCalls = 0;
      final monitor = WhipPublishMonitor(
        room: () => room,
        generation: () => 1,
        isSharing: () => sharing,
        codec: () => codec,
        trackCodec: () => 'h264',
        stopShare: () async {
          stopCalls++;
        },
      );

      monitor.begin(1);
      async.elapse(const Duration(seconds: 2));
      expect(statsCompleters, hasLength(1));

      // 1 本目の getStats 待ちのまま停止→再開始する。
      monitor.cancel();
      monitor.begin(1);
      async.flushMicrotasks();

      // 古い検査が VP8 (コーデック不一致) を返しても新しい共有を止めない。
      statsCompleters[0].complete([
        rtc.StatsReport('codec-1', 'codec', 0, {'mimeType': 'video/VP8'}),
        rtc.StatsReport('out-vid', 'outbound-rtp', 0, {
          'kind': 'video',
          'codecId': 'codec-1',
          'framesSent': 1,
        }),
      ]);
      async.flushMicrotasks();
      expect(stopCalls, 0);
      expect(monitor.stats, isNull);

      // 新しい共有の検査が H.264 統計を返すと反映される。
      async.elapse(const Duration(seconds: 2));
      expect(statsCompleters, hasLength(2));
      statsCompleters[1].complete([
        rtc.StatsReport('codec-1', 'codec', 0, {'mimeType': 'video/H264'}),
        rtc.StatsReport('out-vid', 'outbound-rtp', 0, {
          'kind': 'video',
          'codecId': 'codec-1',
          'encoderImplementation': 'PassthroughH264',
          'framesSent': 5,
          'framesPerSecond': 30.0,
        }),
      ]);
      async.flushMicrotasks();
      async.elapse(Duration.zero);
      async.flushMicrotasks();
      expect(stopCalls, 0);
      expect(monitor.stats?.framesSent, 5);
    });
  });
}
