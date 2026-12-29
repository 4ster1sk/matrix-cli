// 出力デバイス選択（明示デバイスとシステム既定「default」）の解決・適用のテスト。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:mocktail/mocktail.dart';
import 'package:sardry/features/voice/audio_settings.dart';
import 'package:sardry/features/voice/broadcast_settings.dart';
import 'package:sardry/features/voice/controller/voice_audio_input_controller.dart';
import 'package:sardry/features/voice/controller/voice_audio_output_controller.dart';
import 'package:sardry/features/voice/controller/voice_mic_meter_controller.dart';
import 'package:sardry/features/voice/controller/voice_settings_controller.dart';
import 'package:sardry/features/voice/voice_models.dart';

class _MockLkRoom extends Mock implements lk.Room {}

class _MockMicMeter extends Mock implements VoiceMicMeterController {}

lk.MediaDevice _output(String id, String label) =>
    lk.MediaDevice(id, label, 'audiooutput', null);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final speakers = _output('speaker-1', 'Speakers');
  final hdmi = _output('hdmi-1', 'HDMI');
  final pulseDefault = _output('default: Speakers', 'default: Speakers');

  group('isDefaultAudioOutputDevice / findDefaultAudioOutputDevice', () {
    test('Linux PulseAudio の default 疑似デバイスを判定できる', () {
      expect(isDefaultAudioOutputDevice(pulseDefault), isTrue);
      expect(
        isDefaultAudioOutputDevice(
          _output('default: Headphones', 'default: Headphones'),
        ),
        isTrue,
      );
      expect(isDefaultAudioOutputDevice(_output('default', 'default')), isTrue);
      expect(isDefaultAudioOutputDevice(speakers), isFalse);
      expect(isDefaultAudioOutputDevice(hdmi), isFalse);
    });

    test('default 疑似デバイスを優先し、無ければ null を返す（先頭で代用しない）', () {
      expect(
        findDefaultAudioOutputDevice([speakers, pulseDefault, hdmi]),
        pulseDefault,
      );
      expect(findDefaultAudioOutputDevice([speakers, hdmi]), isNull);
      expect(findDefaultAudioOutputDevice(const []), isNull);
    });
  });

  group('VoiceAudioOutputController.resolve', () {
    test('明示デバイスは ID で検索してそのまま返す', () async {
      final found = <String>[];
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async {
          found.add('$id/$input');
          return id == hdmi.deviceId ? hdmi : null;
        },
        audioOutputs: () async => [pulseDefault, speakers, hdmi],
      );

      final device = await controller.resolve(hdmi.deviceId);
      expect(device, hdmi);
      expect(found, ['${hdmi.deviceId}/false']);
    });

    test('明示デバイスが見つからなくても既定へはフォールバックしない', () async {
      var listed = false;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async {
          listed = true;
          return [pulseDefault, speakers];
        },
      );

      expect(await controller.resolve('missing'), isNull);
      expect(listed, isFalse);
    });

    test('null は Linux の default 疑似デバイスへ解決する', () async {
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [speakers, pulseDefault],
        isMobile: false,
      );

      expect(await controller.resolve(null), pulseDefault);
    });

    test('既定の疑似エントリが無いデスクトップでは先頭デバイスを使わない', () async {
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [speakers, hdmi],
        isMobile: false,
      );

      expect(await controller.resolve(null), isNull);
    });

    test('モバイルでは resolve で先頭を選ばず、reset も apply 側で行う', () async {
      var reset = 0;
      final selected = <lk.MediaDevice>[];
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [speakers, hdmi],
        selectGlobal: (device) async => selected.add(device),
        resetPlatformDefault: () async => reset++,
        isMobile: true,
      );

      expect(await controller.resolve(null), isNull);
      expect(reset, 0);
      expect(selected, isEmpty);

      await controller.apply(outputDeviceId: null, rooms: const []);
      expect(reset, 1);
      expect(selected, isEmpty);
    });

    test('モバイルでは default 疑似デバイスがあっても列挙せず null を返す', () async {
      var listed = false;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async {
          listed = true;
          return [pulseDefault, speakers];
        },
        isMobile: true,
      );

      expect(await controller.resolve(null), isNull);
      expect(listed, isFalse);
    });

    test('Web では空 ID の MediaDevice を返して既定出力へ戻す', () async {
      var listed = false;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async {
          listed = true;
          return [speakers];
        },
        isWeb: true,
      );

      final device = await controller.resolve(null);
      expect(device, isNotNull);
      expect(device!.deviceId, isEmpty);
      expect(listed, isFalse);
    });

    test('列挙に失敗しても例外を投げず null を返す', () async {
      var reset = 0;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => throw StateError('enum failed'),
        resetPlatformDefault: () async => reset++,
      );

      expect(await controller.resolve(null), isNull);
      expect(reset, 0);

      await controller.apply(outputDeviceId: null, rooms: const []);
      expect(reset, 1);
    });

    test('明示デバイスの検索に失敗しても例外を投げず null を返す', () async {
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async =>
            throw StateError('find failed'),
      );

      expect(await controller.resolve('speaker-1'), isNull);
    });
  });

  group('VoiceAudioOutputController.apply', () {
    test('ルームが無いときはグローバルへ既定デバイスを選択する', () async {
      final selected = <lk.MediaDevice>[];
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [speakers, pulseDefault],
        selectGlobal: (device) async => selected.add(device),
      );

      await controller.apply(outputDeviceId: null, rooms: const []);
      expect(selected, [pulseDefault]);
    });

    test('接続中の全ルームへ同じデバイスを適用し、グローバルは触らない', () async {
      final room1 = _MockLkRoom();
      final room2 = _MockLkRoom();
      final calls = <(lk.Room, lk.MediaDevice)>[];
      var globalCalls = 0;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async =>
            id == hdmi.deviceId ? hdmi : null,
        audioOutputs: () async => [speakers, pulseDefault],
        selectGlobal: (device) async => globalCalls++,
        selectRoom: (room, device) async => calls.add((room, device)),
      );

      await controller.apply(outputDeviceId: null, rooms: [room1, room2]);
      expect(calls, [(room1, pulseDefault), (room2, pulseDefault)]);
      expect(globalCalls, 0);

      calls.clear();
      await controller.apply(outputDeviceId: hdmi.deviceId, rooms: [room1]);
      expect(calls, [(room1, hdmi)]);
    });

    test('Windows/macOS 相当（疑似既定なし）では default で何も選択しない', () async {
      final room = _MockLkRoom();
      final selected = <lk.MediaDevice>[];
      final applied = <lk.Room>[];
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [hdmi, speakers],
        selectGlobal: (device) async => selected.add(device),
        selectRoom: (room, device) async => applied.add(room),
        isMobile: false,
      );

      await controller.apply(outputDeviceId: null, rooms: const []);
      await controller.apply(outputDeviceId: null, rooms: [room]);
      expect(selected, isEmpty);
      expect(applied, isEmpty);
    });

    test('明示デバイスが見つからない場合は既定リセットも選択もしない', () async {
      var reset = 0;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [pulseDefault],
        resetPlatformDefault: () async => reset++,
        isMobile: true,
      );

      await controller.apply(outputDeviceId: 'missing', rooms: const []);
      expect(reset, 0);
    });

    test('あるルームへの適用が失敗しても残りのルームへ適用を続ける', () async {
      final room1 = _MockLkRoom();
      final room2 = _MockLkRoom();
      final applied = <lk.Room>[];
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [pulseDefault],
        selectRoom: (room, device) async {
          if (identical(room, room1)) throw StateError('disposed');
          applied.add(room);
        },
      );

      await controller.apply(outputDeviceId: null, rooms: [room1, room2]);
      expect(applied, [room2]);
    });

    test('applyToRoom はキャンセル済みなら解決も適用も既定リセットもしない', () async {
      final room = _MockLkRoom();
      var findCalls = 0;
      var applied = 0;
      var reset = 0;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async {
          findCalls++;
          return hdmi;
        },
        audioOutputs: () async => [pulseDefault],
        selectRoom: (room, device) async => applied++,
        resetPlatformDefault: () async => reset++,
        isMobile: true,
      );

      await controller.applyToRoom(
        room,
        hdmi.deviceId,
        isCancelled: () => true,
      );
      expect(findCalls, 0);
      expect(applied, 0);
      expect(reset, 0);
    });

    test('applyToRoom は解決中にキャンセルされたら適用も既定リセットもしない', () async {
      final room = _MockLkRoom();
      var cancelled = false;
      var applied = 0;
      var reset = 0;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async {
          cancelled = true;
          return hdmi;
        },
        audioOutputs: () async {
          cancelled = true;
          return [speakers];
        },
        selectRoom: (room, device) async => applied++,
        resetPlatformDefault: () async => reset++,
        isMobile: false,
      );

      await controller.applyToRoom(room, null, isCancelled: () => cancelled);
      expect(applied, 0);
      expect(reset, 0);
    });

    test('モバイルの applyToRoom はキャンセルされていなければ既定へリセットする', () async {
      final room = _MockLkRoom();
      var reset = 0;
      var applied = 0;
      final controller = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [speakers],
        selectRoom: (room, device) async => applied++,
        resetPlatformDefault: () async => reset++,
        isMobile: true,
      );

      await controller.applyToRoom(room, null);
      expect(reset, 1);
      expect(applied, 0);
    });
  });

  group('VoiceSettingsController の出力デバイス変更', () {
    test('設定を default（null）へ戻すとシステム既定デバイスを選択する', () async {
      var settings = const AudioSettings(outputDeviceId: 'speaker-1');
      final selected = <lk.MediaDevice>[];
      final audioOutput = VoiceAudioOutputController(
        findDevice: (id, {required input}) async => null,
        audioOutputs: () async => [speakers, pulseDefault],
        selectGlobal: (device) async => selected.add(device),
      );
      final micMeter = VoiceMicMeterController(
        settings: () => settings,
        isNeeded: () => false,
        isTransmitting: () => false,
        onTransmitStateChanged: () {},
        onSpeakingChanged: () {},
      );
      addTearDown(micMeter.dispose);
      final controller = VoiceSettingsController(
        settings: () => settings,
        setSettings: (next) => settings = next,
        broadcastSettings: () => const BroadcastSettings(),
        setBroadcastSettings: (_) {},
        micMeter: micMeter,
        state: () => const VoiceCallState(),
        emit: (_) {},
        isSelfMuted: () => false,
        isDeafened: () => false,
        isGateOpen: () => true,
        lkRoom: () => null,
        micTrack: () => null,
        allLkRooms: () => const [],
        applyOwnKeyIndex: () async {},
        applyTransmit: () async {},
        applyNoiseSuppressionToAllRooms: () async {},
        rebuildParticipants: () {},
        activeOrStartingCameraFacing: () => null,
        setCameraEnabled: (_) async {},
        cameraActive: () => false,
        applyCameraEncoding: (_) async {},
        screenShareSharing: () => false,
        applyScreenShareEncoding: (_) async {},
        audioOutput: audioOutput,
      );

      await controller.updateSettings(
        settings.copyWith(clearOutputDevice: true),
      );

      expect(settings.outputDeviceId, isNull);
      expect(selected, [pulseDefault]);
    });
  });

  group('VoiceSettingsController のデバイス列挙・検索', () {
    VoiceSettingsController createController({
      Future<List<lk.MediaDevice>> Function()? audioInputs,
      Future<List<lk.MediaDevice>> Function()? audioOutputs,
      Future<List<lk.MediaDevice>> Function()? enumerateAudioDevices,
    }) {
      const settings = AudioSettings();
      return VoiceSettingsController(
        settings: () => settings,
        setSettings: (_) {},
        broadcastSettings: () => const BroadcastSettings(),
        setBroadcastSettings: (_) {},
        micMeter: VoiceMicMeterController(
          settings: () => settings,
          isNeeded: () => false,
          isTransmitting: () => false,
          onTransmitStateChanged: () {},
          onSpeakingChanged: () {},
        ),
        state: () => const VoiceCallState(),
        emit: (_) {},
        isSelfMuted: () => false,
        isDeafened: () => false,
        isGateOpen: () => true,
        lkRoom: () => null,
        micTrack: () => null,
        allLkRooms: () => const [],
        applyOwnKeyIndex: () async {},
        applyTransmit: () async {},
        applyNoiseSuppressionToAllRooms: () async {},
        rebuildParticipants: () {},
        activeOrStartingCameraFacing: () => null,
        setCameraEnabled: (_) async {},
        cameraActive: () => false,
        applyCameraEncoding: (_) async {},
        screenShareSharing: () => false,
        applyScreenShareEncoding: (_) async {},
        audioOutput: VoiceAudioOutputController(
          findDevice: (_, {required input}) async => null,
        ),
        audioInputs: audioInputs,
        audioOutputs: audioOutputs,
        enumerateAudioDevices: enumerateAudioDevices,
        isAudioBackendAvailable: () => true,
      );
    }

    test('listAudioDevices は入出力デバイスだけを変換して返す', () async {
      final controller = createController(
        enumerateAudioDevices: () async => const [
          lk.MediaDevice('mic-1', '内蔵マイク', 'audioinput', 'g1'),
          lk.MediaDevice('speaker-1', 'スピーカー', 'audiooutput', null),
          lk.MediaDevice('cam-1', 'カメラ', 'videoinput', 'g2'),
        ],
      );

      final devices = await controller.listAudioDevices();
      expect(devices.map((d) => d.id), ['mic-1', 'speaker-1']);
      expect(devices.map((d) => d.isInput), [true, false]);
      expect(devices.first.label, '内蔵マイク');
    });

    test('listAudioDevices は列挙が例外でも空リストにフォールバックする', () async {
      final controller = createController(
        enumerateAudioDevices: () async => throw StateError('denied'),
      );

      expect(await controller.listAudioDevices(), isEmpty);
    });

    test('findDevice は入力・出力それぞれから一致するデバイスを返す', () async {
      const mic = lk.MediaDevice('mic-1', '内蔵マイク', 'audioinput', null);
      const speaker = lk.MediaDevice('speaker-1', 'スピーカー', 'audiooutput', null);
      final controller = createController(
        audioInputs: () async => const [mic],
        audioOutputs: () async => const [speaker],
      );

      expect(await controller.findDevice('mic-1', input: true), mic);
      expect(await controller.findDevice('speaker-1', input: false), speaker);
      expect(await controller.findDevice('unknown', input: true), isNull);
    });

    test('findDevice は検索が例外でも null にフォールバックする', () async {
      final controller = createController(
        audioInputs: () async => throw StateError('denied'),
        audioOutputs: () async => throw StateError('denied'),
      );

      expect(await controller.findDevice('mic-1', input: true), isNull);
      expect(await controller.findDevice('speaker-1', input: false), isNull);
    });
  });

  group('VoiceAudioInputController', () {
    const usbMic = lk.MediaDevice('usb-mic', 'USB マイク', 'audioinput', null);

    test('Android は未通話でも明示デバイスをネイティブ入力へ適用する', () async {
      final selected = <String>[];
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async => null,
        selectNativeInput: (id) async => selected.add(id),
        isAndroid: true,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(inputDeviceId: usbMic.deviceId);

      expect(selected, [usbMic.deviceId]);
    });

    test('Android は通話中もルームではなくネイティブ入力を切り替える', () async {
      final room = _MockLkRoom();
      final selected = <String>[];
      var roomCalls = 0;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async => usbMic,
        selectNativeInput: (id) async => selected.add(id),
        selectRoom: (room, device) async => roomCalls++,
        isAndroid: true,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(inputDeviceId: usbMic.deviceId, room: room);

      expect(selected, [usbMic.deviceId]);
      expect(roomCalls, 0);
    });

    test('Android は null を空文字にして OS 既定入力へ復帰する', () async {
      final selected = <String>[];
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async => null,
        selectNativeInput: (id) async => selected.add(id),
        isAndroid: true,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(inputDeviceId: null);

      expect(selected, ['']);
    });

    test('Android は切り替えが例外でも例外を投げずに握りつぶす', () async {
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async => null,
        selectNativeInput: (id) async => throw StateError('native failed'),
        isAndroid: true,
        isAudioBackendAvailable: () => true,
      );

      await expectLater(
        controller.apply(inputDeviceId: usbMic.deviceId),
        completes,
      );
    });

    test('音声バックエンドが無いときは何もしない', () async {
      var called = false;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async => usbMic,
        selectNativeInput: (id) async => called = true,
        selectRoom: (room, device) async => called = true,
        isAndroid: true,
        isAudioBackendAvailable: () => false,
      );

      await controller.apply(inputDeviceId: usbMic.deviceId);

      expect(called, isFalse);
    });

    test('非 Android はルームがあるとき明示デバイスを選択する', () async {
      final room = _MockLkRoom();
      final selected = <(lk.Room, lk.MediaDevice)>[];
      final found = <(String, bool)>[];
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async {
          found.add((id, input));
          return id == usbMic.deviceId ? usbMic : null;
        },
        selectNativeInput: (id) async => fail('ネイティブ入力を呼ばない'),
        selectRoom: (room, device) async => selected.add((room, device)),
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(inputDeviceId: usbMic.deviceId, room: room);

      expect(found, [(usbMic.deviceId, true)]);
      expect(selected, [(room, usbMic)]);
    });

    test('非 Android はルームが無いときは何もしない', () async {
      var called = false;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async {
          called = true;
          return usbMic;
        },
        selectRoom: (room, device) async => called = true,
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(inputDeviceId: usbMic.deviceId);

      expect(called, isFalse);
    });

    test('非 Android は入力デバイスが null のときは何もしない', () async {
      final room = _MockLkRoom();
      var called = false;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async {
          called = true;
          return usbMic;
        },
        selectRoom: (room, device) async => called = true,
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(inputDeviceId: null, room: room);

      expect(called, isFalse);
    });

    test('非 Android はデバイスが見つからないときは選択しない', () async {
      final room = _MockLkRoom();
      var roomCalls = 0;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async => null,
        selectRoom: (room, device) async => roomCalls++,
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(inputDeviceId: 'missing', room: room);

      expect(roomCalls, 0);
    });

    test('非 Android は検索や選択が例外でも例外を投げずに握りつぶす', () async {
      final room = _MockLkRoom();
      final findController = VoiceAudioInputController(
        findDevice: (id, {required input}) async =>
            throw StateError('find failed'),
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );
      final selectController = VoiceAudioInputController(
        findDevice: (id, {required input}) async => usbMic,
        selectRoom: (room, device) async => throw StateError('select failed'),
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );

      await expectLater(
        findController.apply(inputDeviceId: usbMic.deviceId, room: room),
        completes,
      );
      await expectLater(
        selectController.apply(inputDeviceId: usbMic.deviceId, room: room),
        completes,
      );
    });

    test('isCancelled が true なら Android のネイティブ入力を適用しない', () async {
      var called = false;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async => null,
        selectNativeInput: (id) async => called = true,
        isAndroid: true,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(
        inputDeviceId: usbMic.deviceId,
        isCancelled: () => true,
      );

      expect(called, isFalse);
    });

    test('isCancelled が true なら非 Android のデバイス検索もしない', () async {
      final room = _MockLkRoom();
      var findCalls = 0;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async {
          findCalls++;
          return usbMic;
        },
        selectRoom: (room, device) async {},
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(
        inputDeviceId: usbMic.deviceId,
        room: room,
        isCancelled: () => true,
      );

      expect(findCalls, 0);
    });

    test('非 Android は検索中にキャンセルされたらルームへ適用しない', () async {
      final room = _MockLkRoom();
      var cancelled = false;
      var roomCalls = 0;
      final controller = VoiceAudioInputController(
        findDevice: (id, {required input}) async {
          cancelled = true;
          return usbMic;
        },
        selectRoom: (room, device) async => roomCalls++,
        isAndroid: false,
        isAudioBackendAvailable: () => true,
      );

      await controller.apply(
        inputDeviceId: usbMic.deviceId,
        room: room,
        isCancelled: () => cancelled,
      );

      expect(roomCalls, 0);
    });
  });

  group('VoiceSettingsController の入力デバイス適用', () {
    VoiceSettingsController createController({
      required AudioSettings Function() settings,
      required void Function(AudioSettings) setSettings,
      required VoiceAudioInputController audioInput,
      lk.Room? room,
      VoiceMicMeterController? micMeter,
    }) {
      final meter =
          micMeter ??
          VoiceMicMeterController(
            settings: settings,
            isNeeded: () => false,
            isTransmitting: () => false,
            onTransmitStateChanged: () {},
            onSpeakingChanged: () {},
          );
      if (micMeter == null) addTearDown(meter.dispose);
      return VoiceSettingsController(
        settings: settings,
        setSettings: setSettings,
        broadcastSettings: () => const BroadcastSettings(),
        setBroadcastSettings: (_) {},
        micMeter: meter,
        state: () => const VoiceCallState(),
        emit: (_) {},
        isSelfMuted: () => false,
        isDeafened: () => false,
        isGateOpen: () => true,
        lkRoom: () => room,
        micTrack: () => null,
        allLkRooms: () => const [],
        applyOwnKeyIndex: () async {},
        applyTransmit: () async {},
        applyNoiseSuppressionToAllRooms: () async {},
        rebuildParticipants: () {},
        activeOrStartingCameraFacing: () => null,
        setCameraEnabled: (_) async {},
        cameraActive: () => false,
        applyCameraEncoding: (_) async {},
        screenShareSharing: () => false,
        applyScreenShareEncoding: (_) async {},
        audioOutput: VoiceAudioOutputController(
          findDevice: (_, {required input}) async => null,
        ),
        audioInput: audioInput,
        isAudioBackendAvailable: () => true,
      );
    }

    VoiceAudioInputController recordingInput(List<String> calls) =>
        VoiceAudioInputController(
          findDevice: (_, {required input}) async => null,
          selectNativeInput: (id) async => calls.add(id),
          isAndroid: true,
          isAudioBackendAvailable: () => true,
        );

    test('Android の初回適用では保存設定が既定（null）でも空文字を適用し、同一設定の2回目は再適用しない', () async {
      var settings = const AudioSettings();
      final calls = <String>[];
      final controller = createController(
        settings: () => settings,
        setSettings: (next) => settings = next,
        audioInput: recordingInput(calls),
      );

      await controller.updateSettings(const AudioSettings());
      expect(calls, ['']);

      await controller.updateSettings(const AudioSettings());
      expect(calls, ['']);
    });

    test('入力デバイスを変更すると適用する', () async {
      var settings = const AudioSettings();
      final calls = <String>[];
      final controller = createController(
        settings: () => settings,
        setSettings: (next) => settings = next,
        audioInput: recordingInput(calls),
      );

      await controller.updateSettings(
        settings.copyWith(inputDeviceId: 'usb-mic'),
      );

      expect(settings.inputDeviceId, 'usb-mic');
      expect(calls, ['usb-mic']);
    });

    test('入力デバイスを既定（null）へ戻すと空文字で既定復帰を適用する', () async {
      var settings = const AudioSettings(inputDeviceId: 'usb-mic');
      final calls = <String>[];
      final controller = createController(
        settings: () => settings,
        setSettings: (next) => settings = next,
        audioInput: recordingInput(calls),
      );

      await controller.updateSettings(
        settings.copyWith(clearInputDevice: true),
      );

      expect(settings.inputDeviceId, isNull);
      expect(calls, ['']);
    });

    test('startMicTest は保存済みの入力デバイスを適用してから始める', () async {
      final settings = const AudioSettings(inputDeviceId: 'usb-mic');
      final calls = <String>[];
      final controller = createController(
        settings: () => settings,
        setSettings: (_) {},
        audioInput: recordingInput(calls),
      );

      await controller.startMicTest();

      expect(calls, ['usb-mic']);
    });

    test(
      'startMicTest の apply 中に stopMicTest されたら apply 完了後もマイクテストを開始しない',
      () async {
        final settings = const AudioSettings(inputDeviceId: 'usb-mic');
        final applyStarted = Completer<void>();
        final applyGate = Completer<void>();
        final audioInput = VoiceAudioInputController(
          findDevice: (_, {required input}) async => null,
          selectNativeInput: (id) async {
            applyStarted.complete();
            await applyGate.future;
          },
          isAndroid: true,
          isAudioBackendAvailable: () => true,
        );
        final micMeter = _MockMicMeter();
        when(() => micMeter.stopMicTest()).thenAnswer((_) async {});
        final controller = createController(
          settings: () => settings,
          setSettings: (_) {},
          audioInput: audioInput,
          micMeter: micMeter,
        );

        final startFuture = controller.startMicTest();
        await applyStarted.future;
        await controller.stopMicTest();
        applyGate.complete();
        await startFuture;

        verify(() => micMeter.stopMicTest()).called(1);
        verifyNever(() => micMeter.startMicTest());
      },
    );

    test('startMicTest を連続で呼ぶと最新の開始だけがマイクテストを開始する', () async {
      final settings = const AudioSettings(inputDeviceId: 'usb-mic');
      final firstStarted = Completer<void>();
      final firstGate = Completer<void>();
      var applyCount = 0;
      final audioInput = VoiceAudioInputController(
        findDevice: (_, {required input}) async => null,
        selectNativeInput: (id) async {
          applyCount++;
          if (applyCount == 1) {
            firstStarted.complete();
            await firstGate.future;
          }
        },
        isAndroid: true,
        isAudioBackendAvailable: () => true,
      );
      final micMeter = _MockMicMeter();
      when(() => micMeter.startMicTest()).thenAnswer((_) async {});
      final controller = createController(
        settings: () => settings,
        setSettings: (_) {},
        audioInput: audioInput,
        micMeter: micMeter,
      );

      final first = controller.startMicTest();
      await firstStarted.future;
      final second = controller.startMicTest();
      firstGate.complete();
      await Future.wait([first, second]);

      verify(() => micMeter.startMicTest()).called(1);
    });

    test('listAudioDevices は (isInput, id) の重複を先勝ちで除去する', () async {
      final settings = const AudioSettings();
      final micMeter = VoiceMicMeterController(
        settings: () => settings,
        isNeeded: () => false,
        isTransmitting: () => false,
        onTransmitStateChanged: () {},
        onSpeakingChanged: () {},
      );
      addTearDown(micMeter.dispose);
      final controller = VoiceSettingsController(
        settings: () => settings,
        setSettings: (_) {},
        broadcastSettings: () => const BroadcastSettings(),
        setBroadcastSettings: (_) {},
        micMeter: micMeter,
        state: () => const VoiceCallState(),
        emit: (_) {},
        isSelfMuted: () => false,
        isDeafened: () => false,
        isGateOpen: () => true,
        lkRoom: () => null,
        micTrack: () => null,
        allLkRooms: () => const [],
        applyOwnKeyIndex: () async {},
        applyTransmit: () async {},
        applyNoiseSuppressionToAllRooms: () async {},
        rebuildParticipants: () {},
        activeOrStartingCameraFacing: () => null,
        setCameraEnabled: (_) async {},
        cameraActive: () => false,
        applyCameraEncoding: (_) async {},
        screenShareSharing: () => false,
        applyScreenShareEncoding: (_) async {},
        audioOutput: VoiceAudioOutputController(
          findDevice: (_, {required input}) async => null,
        ),
        enumerateAudioDevices: () async => const [
          lk.MediaDevice('mic-1', '内蔵マイク', 'audioinput', 'g1'),
          lk.MediaDevice('mic-1', '内蔵マイク（重複）', 'audioinput', 'g2'),
          lk.MediaDevice('shared', '入力', 'audioinput', null),
          lk.MediaDevice('shared', '出力', 'audiooutput', null),
          lk.MediaDevice('speaker-1', 'スピーカー', 'audiooutput', null),
          lk.MediaDevice('speaker-1', 'スピーカー（重複）', 'audiooutput', null),
        ],
        isAudioBackendAvailable: () => true,
      );

      final devices = await controller.listAudioDevices();

      expect(devices.map((d) => '${d.isInput}:${d.id}'), [
        'true:mic-1',
        'true:shared',
        'false:shared',
        'false:speaker-1',
      ]);
      expect(devices.first.label, '内蔵マイク');
    });
  });
}
