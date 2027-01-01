import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import 'package:sardry/features/voice/whip/whip_webrtc_init.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('FlutterWebRTC.Method');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    rtc.WebRTC.initialized = false;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    rtc.WebRTC.initialized = false;
  });

  test('SARDRY_WEBRTC_LOG の明示設定を判定できる', () {
    expect(
      isWhipNativeLogConfigured(
        environment: const {'SARDRY_WEBRTC_LOG': 'info'},
      ),
      isTrue,
    );
    expect(
      isWhipNativeLogConfigured(environment: const {'SARDRY_WEBRTC_LOG': ''}),
      isFalse,
    );
    expect(isWhipNativeLogConfigured(environment: const {}), isFalse);
  });

  test('未設定ならネイティブログを有効化せず WebRTC も初期化しない', () {
    enableWhipNativeLogs(environment: const {});
    expect(calls, isEmpty);
    expect(rtc.WebRTC.initialized, isFalse);
  });

  test('WebRTC 未初期化なら明示設定でも初期化しない', () async {
    enableWhipNativeLogs(environment: const {'SARDRY_WEBRTC_LOG': 'warning'});
    await pumpEventQueue();
    expect(calls, isEmpty);
    expect(rtc.WebRTC.initialized, isFalse);
  });

  test('初期化済みで明示設定時は重大度を設定する', () async {
    rtc.WebRTC.initialized = true;
    enableWhipNativeLogs(environment: const {'SARDRY_WEBRTC_LOG': 'warning'});
    await pumpEventQueue();
    expect(
      calls.where((call) => call.method == 'setLogSeverity'),
      hasLength(1),
    );
    expect(
      (calls.last.arguments as Map<dynamic, dynamic>)['severity'],
      'warning',
    );
    expect(calls.where((call) => call.method == 'initialize'), isEmpty);
  });

  test('パススルー切り替えは対応環境でメソッドチャネルを呼ぶ', () async {
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      if (call.method == 'encodedRelayIsSupported') return true;
      return null;
    });
    rtc.WebRTC.initialized = true;
    expect(await setWhipPassthroughEnabled(true), isTrue);
    expect(
      calls.where((call) => call.method == 'encodedRelaySetPassthroughEnabled'),
      hasLength(1),
    );
    final args = calls.last.arguments as Map<dynamic, dynamic>;
    expect(args['enabled'], isTrue);
  });

  test('パススルー切り替えは未対応・失敗時に false を返す', () async {
    rtc.WebRTC.initialized = true;
    // isSupported が false を返す (古いピンなど)。
    expect(await setWhipPassthroughEnabled(true), isFalse);

    calls.clear();
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      if (call.method == 'encodedRelayIsSupported') return true;
      throw PlatformException(code: 'missing', message: 'not implemented');
    });
    expect(await setWhipPassthroughEnabled(true), isFalse);
    expect(
      calls.where((call) => call.method == 'encodedRelaySetPassthroughEnabled'),
      hasLength(1),
    );
  });
}
