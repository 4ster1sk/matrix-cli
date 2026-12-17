// VoiceController のローカル画面共有制御（開始・停止・直列化・連打防止・
// システム音声の同時配信・解放・OS 側終了の検知・設定反映）のテスト。

import 'dart:async';
import 'dart:collection';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/features/voice/broadcast_settings.dart';
import 'package:matrix_voice/features/voice/voice_controller.dart';
import 'package:matrix_voice/features/voice/voice_error_format.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockLkRoom extends Mock implements lk.Room {}

class _MockLocalParticipant extends Mock implements lk.LocalParticipant {}

class _MockScreenShareVideoTrack extends Mock implements lk.LocalVideoTrack {}

class _MockScreenShareAudioTrack extends Mock implements lk.LocalAudioTrack {}

class _MockVideoPublication extends Mock
    implements lk.LocalTrackPublication<lk.LocalVideoTrack> {}

class _MockAudioPublication extends Mock
    implements lk.LocalTrackPublication<lk.LocalAudioTrack> {}

class _MockMatrixRoom extends Mock implements Room {}

class _MockUser extends Mock implements User {}

class _MockRtpSender extends Mock implements rtc.RTCRtpSender {}

/// `MediaStreamTrack.onEnded` と `stop()` 呼び出し回数を持つフェイク。
class _FakeMediaStreamTrack extends Fake implements rtc.MediaStreamTrack {
  @override
  void Function()? onEnded;

  int stopCount = 0;

  @override
  Future<void> stop() async {
    stopCount++;
  }
}

/// 共有ストリーム判定（id 比較）に使うフェイク。
class _FakeMediaStream extends Fake implements rtc.MediaStream {
  _FakeMediaStream(this._id);

  final String _id;

  @override
  String get id => _id;
}

void main() {
  late Client client;
  late _MockLkRoom room;
  late _MockLocalParticipant participant;
  late _MockMatrixRoom matrixRoom;

  setUpAll(() {
    sqfliteFfiInit();
    registerFallbackValue(_MockScreenShareVideoTrack());
    registerFallbackValue(_MockScreenShareAudioTrack());
    registerFallbackValue(_MockVideoPublication());
    registerFallbackValue(_MockAudioPublication());
    registerFallbackValue(const lk.VideoPublishOptions());
    registerFallbackValue(const lk.AudioPublishOptions());
    registerFallbackValue(rtc.RTCRtpParameters());
    registerFallbackValue(_FakeMediaStreamTrack());
    registerFallbackValue(const UserId('@me:example.org'));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    client = Client(
      'screen-share-test',
      database: await MatrixSdkDatabase.init(
        'screen_share_test_${DateTime.now().microsecondsSinceEpoch}',
        database: await databaseFactoryFfi.openDatabase(
          ':memory:',
          options: OpenDatabaseOptions(singleInstance: false),
        ),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    await client.init(
      newUserID: const UserId('@me:example.org'),
      newDeviceID: const DeviceId('DEV0'),
      waitForFirstSync: false,
    );

    room = _MockLkRoom();
    participant = _MockLocalParticipant();
    matrixRoom = _MockMatrixRoom();
    final user = _MockUser();

    when(() => room.localParticipant).thenReturn(participant);
    when(() => room.remoteParticipants)
        .thenReturn(UnmodifiableMapView<String, lk.RemoteParticipant>({}));
    when(() => room.disconnect()).thenAnswer((_) async {});
    when(() => room.dispose()).thenAnswer((_) async => true);

    when(() => participant.isSpeaking).thenReturn(false);
    when(() => participant.connectionQuality)
        .thenReturn(lk.ConnectionQuality.unknown);
    when(() => participant.videoTrackPublications).thenReturn(const []);
    when(() => participant.audioTrackPublications).thenReturn(const []);
    when(() => participant.removePublishedTrack(any()))
        .thenAnswer((_) async {});

    when(() => matrixRoom.id)
        .thenReturn(const RoomId('!screen-share-test:example.org'));
    when(() => matrixRoom.unsafeGetUserFromMemoryOrFallback(any()))
        .thenReturn(user);
    when(() => user.calcDisplayname()).thenReturn('自分');
    when(() => user.avatarUrl).thenReturn(null);
  });

  tearDown(() async {
    await client.dispose(closeDatabase: true);
  });

  _MockScreenShareVideoTrack screenShareVideoTrack({
    _FakeMediaStreamTrack? mediaTrack,
    rtc.MediaStream? mediaStream,
  }) {
    final track = _MockScreenShareVideoTrack();
    when(() => track.stop()).thenAnswer((_) async => true);
    when(() => track.dispose()).thenAnswer((_) async => true);
    when(() => track.mediaStreamTrack)
        .thenReturn(mediaTrack ?? _FakeMediaStreamTrack());
    when(() => track.mediaStream)
        .thenReturn(mediaStream ?? _FakeMediaStream('stream-video'));
    when(() => track.sender).thenReturn(null);
    return track;
  }

  _MockScreenShareAudioTrack screenShareAudioTrack({
    _FakeMediaStreamTrack? mediaTrack,
    rtc.MediaStream? mediaStream,
  }) {
    final track = _MockScreenShareAudioTrack();
    when(() => track.start()).thenAnswer((_) async => true);
    when(() => track.stop()).thenAnswer((_) async => true);
    when(() => track.dispose()).thenAnswer((_) async => true);
    when(() => track.mediaStreamTrack)
        .thenReturn(mediaTrack ?? _FakeMediaStreamTrack());
    when(() => track.mediaStream)
        .thenReturn(mediaStream ?? _FakeMediaStream('stream-video'));
    return track;
  }

  _MockVideoPublication videoPublication(
    String sid, {
    lk.LocalVideoTrack? track,
  }) {
    final publication = _MockVideoPublication();
    when(() => publication.sid).thenReturn(sid);
    if (track != null) when(() => publication.track).thenReturn(track);
    return publication;
  }

  _MockAudioPublication audioPublication(
    String sid, {
    lk.LocalAudioTrack? track,
  }) {
    final publication = _MockAudioPublication();
    when(() => publication.sid).thenReturn(sid);
    if (track != null) when(() => publication.track).thenReturn(track);
    return publication;
  }

  void stubPublishVideo(_MockVideoPublication publication) {
    when(
      () => participant.publishVideoTrack(
        any(),
        publishOptions: any(named: 'publishOptions'),
      ),
    ).thenAnswer((_) async => publication);
  }

  void stubPublishAudio(_MockAudioPublication publication) {
    when(
      () => participant.publishAudioTrack(
        any(),
        publishOptions: any(named: 'publishOptions'),
      ),
    ).thenAnswer((_) async => publication);
  }

  VoiceController createController({
    BroadcastSettings broadcastSettings = const BroadcastSettings(),
    required ScreenShareTracksFactory tracksFactory,
    DesktopSourcesFetcher? sourcesFetcher,
    double Function()? nowMs,
  }) => VoiceController(
    client,
    broadcastSettings: broadcastSettings,
    screenShareTracksFactory: tracksFactory,
    desktopSourcesFetcher: sourcesFetcher,
    screenShareNowMs: nowMs,
  );

  /// 送信統計（outbound-rtp + codec + media-source）を返す。
  List<rtc.StatsReport> senderStats({
    required int sourceWidth,
    required int sourceHeight,
    int bytesSent = 1000,
    String mimeType = 'video/VP8',
    String encoder = 'libvpx',
  }) => [
    rtc.StatsReport('OT1', 'outbound-rtp', 0, {
      'kind': 'video',
      'bytesSent': bytesSent,
      'codecId': 'C1',
      'mediaSourceId': 'S1',
      'encoderImplementation': encoder,
      'frameWidth': 1920,
      'frameHeight': 1080,
      'framesPerSecond': 30.0,
      'qualityLimitationReason': 'none',
    }),
    rtc.StatsReport('C1', 'codec', 0, {'mimeType': mimeType}),
    rtc.StatsReport('S1', 'media-source', 0, {
      'kind': 'video',
      'width': sourceWidth,
      'height': sourceHeight,
    }),
  ];

  /// media-source の寸法が無い送信統計（デスクトップの libwebrtc で起こりうる）。
  /// 分かるのは送信している映像の寸法だけ。
  List<rtc.StatsReport> frameOnlyStats({
    required int frameWidth,
    required int frameHeight,
  }) => [
    rtc.StatsReport('OT1', 'outbound-rtp', 0, {
      'kind': 'video',
      'bytesSent': 1000,
      'mediaSourceId': 'S1',
      'frameWidth': frameWidth,
      'frameHeight': frameHeight,
    }),
    rtc.StatsReport('S1', 'media-source', 0, {'kind': 'video'}),
  ];

  final localStreamId = '@me:example.org|DEV0|screenShare';

  group('画面共有の開始・停止', () {
    test('開始で映像を simulcast なしで公開し、状態とローカル配信一覧を更新する', () async {
      final mediaTrack = _FakeMediaStreamTrack();
      final video = screenShareVideoTrack(mediaTrack: mediaTrack);
      final publication = videoPublication('TR_SHARE', track: video);
      MvScreenShareCaptureOptions? capturedOptions;

      final vc = createController(
        tracksFactory: (options) async {
          capturedOptions = options;
          return [video];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1', sourceName: 'モニター 1');

      // 既定の 30fps / カーソルありで、元の解像度のままキャプチャする
      // （1080p への縮小は送信側で行う）。
      expect(capturedOptions, isNotNull);
      expect(capturedOptions!.sourceId, 'screen:1');
      expect(capturedOptions!.maxFrameRate, kDefaultScreenShareFps.toDouble());
      final mandatory =
          capturedOptions!.toMediaConstraintsMap()['mandatory']
              as Map<String, dynamic>;
      expect(mandatory.containsKey('maxWidth'), isFalse);
      expect(capturedOptions!.params.dimensions.width, 1920);
      expect(capturedOptions!.params.dimensions.height, 1080);
      expect(capturedOptions!.showCursor, isTrue);
      expect(capturedOptions!.captureScreenAudio, isFalse);

      final published = verify(
        () => participant.publishVideoTrack(
          captureAny(),
          publishOptions: captureAny(named: 'publishOptions'),
        ),
      ).captured;
      expect(published[0], same(video));
      final publishOptions = published[1] as lk.VideoPublishOptions;
      expect(publishOptions.simulcast, isFalse);
      expect(
        publishOptions.screenShareEncoding?.maxBitrate,
        kDefaultScreenShareBitrateKbps * 1000,
      );
      expect(
        publishOptions.screenShareEncoding?.maxFramerate,
        kDefaultScreenShareFps,
      );

      expect(vc.state.screenShareEnabled, isTrue);
      expect(vc.state.screenShareBusy, isFalse);
      expect(vc.state.screenShareSourceName, 'モニター 1');

      expect(vc.state.videoStreams, isNotEmpty);
      final local = vc.state.videoStreams.first;
      expect(local.streamId, localStreamId);
      expect(local.isLocal, isTrue);
      expect(local.source, VoiceVideoSource.screenShare);
      expect(local.hasAudio, isFalse);
      expect(local.trackId, 'TR_SHARE');
      expect(vc.state.watchedStreamIds, contains(localStreamId));
      expect(vc.videoTrackFor(localStreamId), same(video));
    });

    test('停止で unpublish と stop/dispose を行い、状態と視聴 ID をクリアする', () async {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1', sourceName: 'モニター 1');
      expect(vc.state.screenShareEnabled, isTrue);

      await vc.stopScreenShare();

      verify(() => participant.removePublishedTrack('TR_SHARE')).called(1);
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
      expect(vc.state.screenShareBusy, isFalse);
      expect(vc.state.screenShareSourceName, isNull);
      expect(vc.state.videoStreams, isEmpty);
      expect(vc.state.watchedStreamIds, isNot(contains(localStreamId)));
    });

    test(
      'full reconnect で publication の sid が変わっても現在の sid で unpublish する',
      () async {
        final video = screenShareVideoTrack();
        final oldPublication = videoPublication('TR_OLD', track: video);
        final vc = createController(tracksFactory: (_) async => [video]);
        addTearDown(vc.dispose);
        vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
        stubPublishVideo(oldPublication);
        when(() => participant.videoTrackPublications)
            .thenReturn([oldPublication]);

        await vc.startScreenShare(sourceId: 'screen:1');

        // full reconnect 後は同じトラックが新しい sid で publish し直される。
        final newPublication = videoPublication('TR_NEW', track: video);
        when(() => participant.videoTrackPublications)
            .thenReturn([newPublication]);

        await vc.stopScreenShare();

        verify(() => participant.removePublishedTrack('TR_NEW')).called(1);
        verifyNever(() => participant.removePublishedTrack('TR_OLD'));
        verify(() => video.stop()).called(1);
        verify(() => video.dispose()).called(1);
        expect(vc.state.screenShareEnabled, isFalse);
      },
    );
  });

  group('画面共有の接続状態ガード', () {
    test('LiveKit ルームへ接続していなければ開始しない', () async {
      var factoryCalls = 0;
      final vc = createController(
        tracksFactory: (_) async {
          factoryCalls++;
          return [screenShareVideoTrack()];
        },
      );
      addTearDown(vc.dispose);

      await vc.startScreenShare(sourceId: 'screen:1');

      expect(factoryCalls, 0);
      expect(vc.state.screenShareEnabled, isFalse);
      expect(vc.state.screenShareBusy, isFalse);
    });

    test('再接続中は開始しない（factory を呼ばない）', () async {
      var factoryCalls = 0;
      final vc = createController(
        tracksFactory: (_) async {
          factoryCalls++;
          return [screenShareVideoTrack()];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(
        room,
        status: VoiceConnectionStatus.reconnecting,
      );

      await vc.startScreenShare(sourceId: 'screen:1');

      expect(factoryCalls, 0);
      verifyNever(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      );
      expect(vc.state.screenShareEnabled, isFalse);
    });

    test('再接続中でも停止は実行され、キャプチャを解放する', () async {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1');
      vc.debugSetConnectionStatusForCameraTest(
        VoiceConnectionStatus.reconnecting,
      );

      await vc.stopScreenShare();

      verify(() => participant.removePublishedTrack('TR_SHARE')).called(1);
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
    });
  });

  group('画面共有の連打防止と直列化', () {
    test('共有中の再開始は無視する', () async {
      var factoryCalls = 0;
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final vc = createController(
        tracksFactory: (_) async {
          factoryCalls++;
          return [video];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1', sourceName: 'モニター 1');
      await vc.startScreenShare(sourceId: 'screen:2', sourceName: 'モニター 2');

      expect(factoryCalls, 1);
      verify(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).called(1);
      expect(vc.state.screenShareSourceName, 'モニター 1');
    });

    test('開始処理中（busy）の開始は無視する', () async {
      var factoryCalls = 0;
      final video = screenShareVideoTrack();
      final gate = Completer<void>();
      final factoryCalled = Completer<void>();
      final vc = createController(
        tracksFactory: (_) async {
          factoryCalls++;
          if (!factoryCalled.isCompleted) factoryCalled.complete();
          await gate.future;
          return [video];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(videoPublication('TR_SHARE', track: video));

      final start = vc.startScreenShare(sourceId: 'screen:1');
      await factoryCalled.future;
      expect(vc.state.screenShareBusy, isTrue);

      // 2 回目は busy なので factory を呼ばずに戻る。
      await vc.startScreenShare(sourceId: 'screen:2');
      expect(factoryCalls, 1);

      gate.complete();
      await start;
      expect(factoryCalls, 1);
      expect(vc.state.screenShareEnabled, isTrue);
    });

    test('トラック生成待ちに停止されたら publish せず、生成したトラックを破棄する', () async {
      final video = screenShareVideoTrack();
      final gate = Completer<void>();
      final factoryCalled = Completer<void>();
      final vc = createController(
        tracksFactory: (_) async {
          if (!factoryCalled.isCompleted) factoryCalled.complete();
          await gate.future;
          return [video];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(videoPublication('TR_SHARE', track: video));

      final start = vc.startScreenShare(sourceId: 'screen:1');
      await factoryCalled.future;
      final stop = vc.stopScreenShare();
      gate.complete();
      await start;
      await stop;

      verifyNever(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      );
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
      expect(vc.state.screenShareBusy, isFalse);
    });

    test('publish 待ちに停止されたら unpublish して破棄し、共有状態を残さない', () async {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final publishGate = Completer<void>();
      final publishCalled = Completer<void>();
      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async {
        if (!publishCalled.isCompleted) publishCalled.complete();
        await publishGate.future;
        return publication;
      });
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      final start = vc.startScreenShare(sourceId: 'screen:1');
      await publishCalled.future;
      final stop = vc.stopScreenShare();
      publishGate.complete();
      await start;
      await stop;

      verify(() => participant.removePublishedTrack('TR_SHARE')).called(1);
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
      expect(vc.state.screenShareBusy, isFalse);
      expect(vc.state.videoStreams, isEmpty);
    });

    test('開始直後に停止されたらポータルを開かず factory も呼ばない', () async {
      var factoryCalls = 0;
      final vc = createController(
        tracksFactory: (_) async {
          factoryCalls++;
          return [screenShareVideoTrack()];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);

      final start = vc.startScreenShare(sourceId: 'screen:1');
      final stop = vc.stopScreenShare();
      await start;
      await stop;

      expect(factoryCalls, 0);
      verifyNever(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      );
      expect(vc.state.screenShareEnabled, isFalse);
    });

    test('生成待ちの停止ではキャンセル例外を投げない（ピッカー由来でない中断）', () async {
      final video = screenShareVideoTrack();
      final gate = Completer<void>();
      final factoryCalled = Completer<void>();
      final vc = createController(
        tracksFactory: (_) async {
          if (!factoryCalled.isCompleted) factoryCalled.complete();
          await gate.future;
          return [video];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(videoPublication('TR_SHARE', track: video));

      final start = vc.startScreenShare(sourceId: 'screen:1');
      await factoryCalled.future;
      final stop = vc.stopScreenShare();
      gate.complete();

      await expectLater(start, completes);
      await expectLater(stop, completes);
      expect(vc.state.screenShareEnabled, isFalse);
    });
  });

  group('画面共有のシステム音声', () {
    test('音声共有 ON では映像と音声を publish し、停止で両方 unpublish する', () async {
      final video = screenShareVideoTrack();
      final audio = screenShareAudioTrack();
      final videoPub = videoPublication('TR_SHARE', track: video);
      final audioPub = audioPublication('TR_AUDIO', track: audio);
      MvScreenShareCaptureOptions? capturedOptions;
      final vc = createController(
        broadcastSettings: const BroadcastSettings(
          screenShareAudioEnabled: true,
        ),
        tracksFactory: (options) async {
          capturedOptions = options;
          return [video, audio];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(videoPub);
      stubPublishAudio(audioPub);
      when(() => participant.videoTrackPublications).thenReturn([videoPub]);
      when(() => participant.audioTrackPublications).thenReturn([audioPub]);

      await vc.startScreenShare(sourceId: 'screen:1');

      expect(capturedOptions!.captureScreenAudio, isTrue);
      final publishedAudio = verify(
        () => participant.publishAudioTrack(
          captureAny(),
          publishOptions: captureAny(named: 'publishOptions'),
        ),
      ).captured;
      expect(publishedAudio[0], same(audio));
      expect((publishedAudio[1] as lk.AudioPublishOptions).red, isFalse);
      expect(vc.state.screenShareEnabled, isTrue);
      // ローカル配信音声は再生しないため、UI 向けの hasAudio は false のまま。
      expect(vc.state.videoStreams.first.hasAudio, isFalse);

      await vc.stopScreenShare();

      verify(() => participant.removePublishedTrack('TR_SHARE')).called(1);
      verify(() => participant.removePublishedTrack('TR_AUDIO')).called(1);
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      verify(() => audio.stop()).called(1);
      verify(() => audio.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
    });

    test('音声の publish に失敗しても映像の共有は続き、共有 MediaStream を壊さず音声だけ止める', () async {
      final sharedStream = _FakeMediaStream('shared-display-stream');
      final videoMediaTrack = _FakeMediaStreamTrack();
      final audioMediaTrack = _FakeMediaStreamTrack();
      final video = screenShareVideoTrack(
        mediaTrack: videoMediaTrack,
        mediaStream: sharedStream,
      );
      final audio = screenShareAudioTrack(
        mediaTrack: audioMediaTrack,
        mediaStream: sharedStream,
      );
      final videoPub = videoPublication('TR_SHARE', track: video);
      final vc = createController(
        broadcastSettings: const BroadcastSettings(
          screenShareAudioEnabled: true,
        ),
        tracksFactory: (_) async => [video, audio],
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(videoPub);
      when(
        () => participant.publishAudioTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenThrow(StateError('audio failed'));
      when(() => participant.videoTrackPublications).thenReturn([videoPub]);

      await vc.startScreenShare(sourceId: 'screen:1');

      expect(vc.state.screenShareEnabled, isTrue);
      expect(vc.state.screenShareSourceName, isNull);
      // publishAudioTrack 内部の shouldStopOnFailure で共有ストリームが破棄されないよう
      // 先に start() が呼ばれ、失敗時は mediaStreamTrack.stop() のみを呼ぶ。
      verify(() => audio.start()).called(1);
      expect(audioMediaTrack.stopCount, 1);
      verifyNever(() => audio.stop());
      verifyNever(() => audio.dispose());
      verifyNever(() => video.stop());
      verifyNever(() => video.dispose());
      expect(videoMediaTrack.stopCount, 0);
      verifyNever(() => participant.removePublishedTrack('TR_AUDIO'));

      await vc.stopScreenShare();
      verify(() => participant.removePublishedTrack('TR_SHARE')).called(1);
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
    });

    test('映像と音声以外の余ったトラックは共有ストリームを壊さず止める', () async {
      final sharedStream = _FakeMediaStream('shared-display-stream');
      final video = screenShareVideoTrack(mediaStream: sharedStream);
      final videoPub = videoPublication('TR_SHARE', track: video);
      final extraSharedMediaTrack = _FakeMediaStreamTrack();
      final extraSharedVideo = screenShareVideoTrack(
        mediaTrack: extraSharedMediaTrack,
        mediaStream: sharedStream,
      );
      final extraOtherVideo = screenShareVideoTrack(
        mediaStream: _FakeMediaStream('other-stream'),
      );
      final vc = createController(
        tracksFactory: (_) async => [video, extraSharedVideo, extraOtherVideo],
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(videoPub);
      when(() => participant.videoTrackPublications).thenReturn([videoPub]);

      await vc.startScreenShare(sourceId: 'screen:1');

      // 先頭の映像だけが publish され、余った映像は publish されない。
      verify(
        () => participant.publishVideoTrack(
          video,
          publishOptions: any(named: 'publishOptions'),
        ),
      ).called(1);
      verifyNever(
        () => participant.publishVideoTrack(
          extraSharedVideo,
          publishOptions: any(named: 'publishOptions'),
        ),
      );
      // 共有ストリームに属する余りトラックは mediaStreamTrack.stop() のみ呼ぶ。
      expect(extraSharedMediaTrack.stopCount, 1);
      verifyNever(() => extraSharedVideo.stop());
      verifyNever(() => extraSharedVideo.dispose());
      // 別ストリームの余りトラックはそのまま stop/dispose してよい。
      verify(() => extraOtherVideo.stop()).called(1);
      verify(() => extraOtherVideo.dispose()).called(1);
      verifyNever(() => video.stop());
      expect(vc.state.screenShareEnabled, isTrue);
    });
  });

  group('OS 側での共有終了（onEnded）', () {
    test('映像トラックの onEnded で自動停止し、二重発火しても二重停止しない', () async {
      final mediaTrack = _FakeMediaStreamTrack();
      final video = screenShareVideoTrack(mediaTrack: mediaTrack);
      final publication = videoPublication('TR_SHARE', track: video);
      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      var removeCalls = 0;
      var stopCalls = 0;
      var disposeCalls = 0;
      when(() => participant.removePublishedTrack(any())).thenAnswer((_) async {
        removeCalls++;
      });
      when(() => video.stop()).thenAnswer((_) async {
        stopCalls++;
        return true;
      });
      when(() => video.dispose()).thenAnswer((_) async {
        disposeCalls++;
        return true;
      });

      await vc.startScreenShare(sourceId: 'screen:1');
      expect(mediaTrack.onEnded, isNotNull);

      mediaTrack.onEnded!();
      await vc.waitForScreenShareOperations();

      expect(removeCalls, 1);
      expect(stopCalls, 1);
      expect(disposeCalls, 1);
      expect(vc.state.screenShareEnabled, isFalse);

      // 停止済みのトラックが再度 onEnded を出しても、もう停止処理は走らない。
      mediaTrack.onEnded!();
      await vc.waitForScreenShareOperations();

      expect(removeCalls, 1);
      expect(stopCalls, 1);
      expect(disposeCalls, 1);
      expect(vc.state.screenShareEnabled, isFalse);
    });

    test('publish 待ちに OS 側で終了したら unpublish して破棄し、例外にしない', () async {
      final mediaTrack = _FakeMediaStreamTrack();
      final video = screenShareVideoTrack(mediaTrack: mediaTrack);
      final publication = videoPublication('TR_SHARE', track: video);
      final publishGate = Completer<void>();
      final publishCalled = Completer<void>();
      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenAnswer((_) async {
        if (!publishCalled.isCompleted) publishCalled.complete();
        await publishGate.future;
        return publication;
      });
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      final start = vc.startScreenShare(sourceId: 'screen:1');
      await publishCalled.future;

      // publish 待ちの間に OS 側でキャプチャが終了する（videoEnded による中断）。
      mediaTrack.onEnded!();
      publishGate.complete();

      // 停止操作ではないため例外にはせず、publish 済みの publication は外す。
      await expectLater(start, completes);
      verify(() => participant.removePublishedTrack('TR_SHARE')).called(1);
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
      expect(vc.state.screenShareBusy, isFalse);
      expect(vc.state.videoStreams, isEmpty);
    });
  });

  group('画面共有の解放（退出・破棄）', () {
    test('leave で映像・音声を stop/dispose し、removePublishedTrack は呼ばない', () async {
      final video = screenShareVideoTrack();
      final audio = screenShareAudioTrack();
      final videoPub = videoPublication('TR_SHARE', track: video);
      final audioPub = audioPublication('TR_AUDIO', track: audio);
      final vc = createController(
        broadcastSettings: const BroadcastSettings(
          screenShareAudioEnabled: true,
        ),
        tracksFactory: (_) async => [video, audio],
      );
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(videoPub);
      stubPublishAudio(audioPub);
      when(() => participant.videoTrackPublications).thenReturn([videoPub]);
      when(() => participant.audioTrackPublications).thenReturn([audioPub]);

      await vc.startScreenShare(sourceId: 'screen:1');
      await vc.leave();

      // 退出時は切断と競合する removePublishedTrack を呼ばず、端末だけ解放する。
      verifyNever(() => participant.removePublishedTrack(any()));
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      verify(() => audio.stop()).called(1);
      verify(() => audio.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
    });

    test('dispose でも共有中のトラックを stop/dispose する', () async {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final vc = createController(tracksFactory: (_) async => [video]);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1');
      await vc.dispose();

      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
    });

    test('トラック生成待ちに退出したら publish せず、生成された映像と音声を破棄する', () async {
      final video = screenShareVideoTrack();
      final audio = screenShareAudioTrack();
      final gate = Completer<void>();
      final factoryCalled = Completer<void>();
      final vc = createController(
        broadcastSettings: const BroadcastSettings(
          screenShareAudioEnabled: true,
        ),
        tracksFactory: (_) async {
          if (!factoryCalled.isCompleted) factoryCalled.complete();
          await gate.future;
          return [video, audio];
        },
      );
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);

      final start = vc.startScreenShare(sourceId: 'screen:1');
      await factoryCalled.future;
      // getUserMedia（キャプチャ）の完了待ちの間に退出する。
      await vc.leave();
      gate.complete();
      await expectLater(start, completes);

      verifyNever(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      );
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      verify(() => audio.stop()).called(1);
      verify(() => audio.dispose()).called(1);
      // 退出後の状態（未接続・共有なし）を残し、遅れて完了した開始処理で上書きしない。
      expect(vc.state.status, VoiceConnectionStatus.disconnected);
      expect(vc.state.isActive, isFalse);
      expect(vc.state.screenShareEnabled, isFalse);
      expect(vc.state.screenShareBusy, isFalse);
    });
  });

  group('画面共有の開始失敗の分類', () {
    final cases = <String, ({Object error, VoiceScreenShareErrorCode code})>{
      'PlatformException(NotAllowedError)': (
        error: PlatformException(
          code: 'NotAllowedError',
          message: 'NotAllowedError',
        ),
        code: VoiceScreenShareErrorCode.permissionDenied,
      ),
      'NotFound': (
        error: StateError('NotFound'),
        code: VoiceScreenShareErrorCode.sourceNotFound,
      ),
      'source not found': (
        error: StateError('source not found'),
        code: VoiceScreenShareErrorCode.sourceNotFound,
      ),
      'Incorrect video->deviceId': (
        error: StateError('Incorrect video->deviceId'),
        code: VoiceScreenShareErrorCode.sourceNotFound,
      ),
      'それ以外': (
        error: StateError('boom'),
        code: VoiceScreenShareErrorCode.unavailable,
      ),
    };

    for (final entry in cases.entries) {
      test('キャプチャ失敗（${entry.key}）を ${entry.value.code.name} に分類する', () async {
        final vc = createController(
          tracksFactory: (_) async => throw entry.value.error,
        );
        addTearDown(vc.dispose);
        vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);

        await expectLater(
          vc.startScreenShare(sourceId: 'screen:1'),
          throwsA(
            isA<VoiceScreenShareException>().having(
              (e) => e.code,
              'code',
              entry.value.code,
            ),
          ),
        );
        expect(vc.state.screenShareEnabled, isFalse);
        expect(vc.state.screenShareBusy, isFalse);
      });
    }

    test('publish 失敗は publishFailed になり、トラックを解放する', () async {
      final video = screenShareVideoTrack();
      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      when(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).thenThrow(StateError('publish failed'));

      await expectLater(
        vc.startScreenShare(sourceId: 'screen:1'),
        throwsA(
          isA<VoiceScreenShareException>().having(
            (e) => e.code,
            'code',
            VoiceScreenShareErrorCode.publishFailed,
          ),
        ),
      );

      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
      expect(vc.state.screenShareBusy, isFalse);
    });

    test('映像トラックが得られなければ unavailable にして破棄する', () async {
      final audio = screenShareAudioTrack();
      final vc = createController(tracksFactory: (_) async => [audio]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);

      await expectLater(
        vc.startScreenShare(sourceId: 'screen:1'),
        throwsA(
          isA<VoiceScreenShareException>().having(
            (e) => e.code,
            'code',
            VoiceScreenShareErrorCode.unavailable,
          ),
        ),
      );

      verify(() => audio.stop()).called(1);
      verify(() => audio.dispose()).called(1);
      expect(vc.state.screenShareEnabled, isFalse);
    });
  });

  group('画面共有のキャプチャ元一覧', () {
    const sources = [
      VoiceScreenShareSource(id: 'screen:1', name: 'モニター 1', isWindow: false),
      VoiceScreenShareSource(id: 'window:1', name: 'ターミナル', isWindow: true),
    ];

    test('Wayland セッションでは Screen のみ、それ以外では Screen と Window を要求する', () {
      expect(
        desktopCaptureSourceTypes(
          isLinux: true,
          environment: const {
            'XDG_SESSION_TYPE': 'wayland',
            'WAYLAND_DISPLAY': 'wayland-0',
          },
        ),
        const [rtc.SourceType.Screen],
      );
      expect(
        desktopCaptureSourceTypes(
          isLinux: true,
          environment: const {'XDG_SESSION_TYPE': 'x11', 'DISPLAY': ':0'},
        ),
        const [rtc.SourceType.Screen, rtc.SourceType.Window],
      );
      expect(
        desktopCaptureSourceTypes(
          isLinux: false,
          environment: const {
            'XDG_SESSION_TYPE': 'wayland',
            'WAYLAND_DISPLAY': 'wayland-0',
          },
        ),
        const [rtc.SourceType.Screen, rtc.SourceType.Window],
      );
    });

    test('fetcher の結果をそのまま返す', () async {
      final vc = createController(
        tracksFactory: (_) async => const [],
        sourcesFetcher: () async => sources,
      );
      addTearDown(vc.dispose);

      expect(await vc.listScreenShareSources(), sources);
    });

    test('取得に失敗したら unavailable の例外にする', () async {
      final vc = createController(
        tracksFactory: (_) async => const [],
        sourcesFetcher: () async => throw StateError('boom'),
      );
      addTearDown(vc.dispose);

      await expectLater(
        vc.listScreenShareSources(),
        throwsA(
          isA<VoiceScreenShareException>().having(
            (e) => e.code,
            'code',
            VoiceScreenShareErrorCode.unavailable,
          ),
        ),
      );
    });
  });

  group('配信中の設定変更', () {
    test('FPS・ビットレートの変更を送信エンコーディングへ即時反映する', () async {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final sender = _MockRtpSender();
      final encoding = rtc.RTCRtpEncoding(
        maxBitrate: kDefaultScreenShareBitrateKbps * 1000,
        maxFramerate: kDefaultScreenShareFps,
      );
      final parameters = rtc.RTCRtpParameters(encodings: [encoding]);
      when(() => sender.parameters).thenReturn(parameters);
      when(() => sender.setParameters(any())).thenAnswer((_) async => true);
      when(() => video.sender).thenReturn(sender);

      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1');
      await vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareFps: 50,
          screenShareBitrateKbps: 8000,
        ),
      );

      expect(encoding.maxBitrate, 8000 * 1000);
      expect(encoding.maxFramerate, 50);
      final sent = verify(() => sender.setParameters(captureAny())).captured;
      expect(sent.single, same(parameters));
      expect(vc.state.screenShareEnabled, isTrue);
    });

    test('エンコーディングがまだ無ければ何もせず、共有は継続する', () async {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final sender = _MockRtpSender();
      when(() => sender.parameters).thenReturn(rtc.RTCRtpParameters());
      when(() => video.sender).thenReturn(sender);

      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1');
      await vc.updateBroadcastSettings(
        const BroadcastSettings(screenShareBitrateKbps: 6000),
      );

      verifyNever(() => sender.setParameters(any()));
      expect(vc.state.screenShareEnabled, isTrue);
    });

    test('解像度・システム音声の変更では共有を再起動しない', () async {
      var factoryCalls = 0;
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final vc = createController(
        tracksFactory: (_) async {
          factoryCalls++;
          return [video];
        },
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1');

      await vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.p720,
          screenShareAudioEnabled: true,
          screenShareShowCursor: false,
        ),
      );

      expect(factoryCalls, 1);
      verify(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).called(1);
      verifyNever(() => participant.removePublishedTrack(any()));
      expect(vc.state.screenShareEnabled, isTrue);
    });

    test('setParameters が拒否されたら元のエンコーディング値へ戻し、次回再試行できる', () async {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final sender = _MockRtpSender();
      final encoding = rtc.RTCRtpEncoding(
        maxBitrate: kDefaultScreenShareBitrateKbps * 1000,
        maxFramerate: kDefaultScreenShareFps,
      );
      final parameters = rtc.RTCRtpParameters(encodings: [encoding]);
      var callCount = 0;
      when(() => sender.parameters).thenReturn(parameters);
      when(() => sender.setParameters(any())).thenAnswer((_) async {
        callCount++;
        return callCount >= 2;
      });
      when(() => video.sender).thenReturn(sender);

      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);

      await vc.startScreenShare(sourceId: 'screen:1');

      // 1 回目は拒否される → キャッシュ済み encoding は元の値に戻る。
      await vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareFps: 45,
          screenShareBitrateKbps: 6000,
        ),
      );
      expect(encoding.maxBitrate, kDefaultScreenShareBitrateKbps * 1000);
      expect(encoding.maxFramerate, kDefaultScreenShareFps);

      // 別の値へ変えてから同じ値へ戻したときも、changed == true で再試行され成功する。
      await vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareFps: 45,
          screenShareBitrateKbps: 6000,
        ),
      );
      // 同じ BroadcastSettings だと prev == next でスキップされるため、ビットレートを変えて検証。
      await vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareFps: 45,
          screenShareBitrateKbps: 6500,
        ),
      );
      expect(callCount, 2);
      expect(encoding.maxBitrate, 6500 * 1000);
      expect(encoding.maxFramerate, 45);
    });
  });

  group('送信解像度の調整と送信統計', () {
    ({
      VoiceController vc,
      _MockRtpSender sender,
      rtc.RTCRtpEncoding encoding,
      _MockScreenShareVideoTrack video,
    })
    setUpSharing({
      BroadcastSettings settings = const BroadcastSettings(),
      double Function()? nowMs,
    }) {
      final video = screenShareVideoTrack();
      final publication = videoPublication('TR_SHARE', track: video);
      final sender = _MockRtpSender();
      final encoding = rtc.RTCRtpEncoding(
        maxBitrate: settings.screenShareBitrateKbps * 1000,
        maxFramerate: settings.screenShareFps,
      );
      final parameters = rtc.RTCRtpParameters(encodings: [encoding]);
      when(() => sender.parameters).thenReturn(parameters);
      when(() => sender.setParameters(any())).thenAnswer((_) async => true);
      when(() => video.sender).thenReturn(sender);
      final vc = createController(
        broadcastSettings: settings,
        tracksFactory: (_) async => [video],
        nowMs: nowMs,
      );
      addTearDown(vc.dispose);
      vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
      stubPublishVideo(publication);
      when(() => participant.videoTrackPublications).thenReturn([publication]);
      return (vc: vc, sender: sender, encoding: encoding, video: video);
    }

    test('統計で分かった元の映像の寸法から、送信解像度の枠へ縮小する', () async {
      final t = setUpSharing();
      when(() => t.sender.getStats()).thenAnswer(
        (_) async => senderStats(sourceWidth: 3840, sourceHeight: 2160),
      );
      await t.vc.startScreenShare(sourceId: 'screen:1');

      await t.vc.debugPollScreenShareStats();

      // 4K を既定の 1080p 枠へ: 半分。
      expect(t.encoding.scaleResolutionDownBy, 2.0);
      final stats = t.vc.screenShareStats;
      expect(stats, isNotNull);
      expect(stats!.sample.encoderImplementation, 'libvpx');
      expect(stats.sample.sourceWidth, 3840);
    });

    test('共有中に解像度を変えると、キャプチャし直さずに送信側の倍率だけを変える', () async {
      final t = setUpSharing();
      when(() => t.sender.getStats()).thenAnswer(
        (_) async => senderStats(sourceWidth: 3840, sourceHeight: 2160),
      );
      await t.vc.startScreenShare(sourceId: 'screen:1');
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 2.0);

      // 720p へ下げる → 3 倍。
      await t.vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.p720,
        ),
      );
      expect(t.encoding.scaleResolutionDownBy, 3.0);

      // 元の解像度へ上げる → 1 倍。
      await t.vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.source,
        ),
      );
      expect(t.encoding.scaleResolutionDownBy, 1.0);

      // カスタム 1280x1080 → 幅で決まる 3 倍。
      await t.vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.custom,
          screenShareCustomWidth: 1280,
          screenShareCustomHeight: 1080,
        ),
      );
      expect(t.encoding.scaleResolutionDownBy, 3.0);

      // キャプチャ・公開し直していない（公開は開始時の 1 回だけ）。
      verify(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: any(named: 'publishOptions'),
        ),
      ).called(1);
      verifyNever(() => participant.removePublishedTrack(any()));
    });

    test('元の映像の寸法が変わったら（ウィンドウのサイズ変更）倍率を合わせ直す', () async {
      final t = setUpSharing();
      var width = 3840;
      var height = 2160;
      when(() => t.sender.getStats()).thenAnswer(
        (_) async => senderStats(sourceWidth: width, sourceHeight: height),
      );
      await t.vc.startScreenShare(sourceId: 'screen:1');
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 2.0);

      width = 1920;
      height = 1080;
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 1.0);

      // 変わらなければ setParameters を呼ばない。
      clearInteractions(t.sender);
      await t.vc.debugPollScreenShareStats();
      verifyNever(() => t.sender.setParameters(any()));
    });

    test('寸法が分からないうちの解像度変更は倍率を変えず、ビットレートだけ反映する', () async {
      final t = setUpSharing();
      await t.vc.startScreenShare(sourceId: 'screen:1');

      await t.vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.p720,
          screenShareBitrateKbps: 9000,
        ),
      );

      // 寸法が分からないので倍率は既定の 1 倍のまま。
      expect(t.encoding.scaleResolutionDownBy, 1.0);
      expect(t.encoding.maxBitrate, 9000 * 1000);
    });

    test('media-source に寸法が無くても、送信中の映像の寸法と倍率から元の寸法を推定して縮小する', () async {
      var now = 0.0;
      final t = setUpSharing(nowMs: () => now);
      var frameWidth = 3840;
      var frameHeight = 2160;
      when(() => t.sender.getStats()).thenAnswer(
        (_) async =>
            frameOnlyStats(frameWidth: frameWidth, frameHeight: frameHeight),
      );
      await t.vc.startScreenShare(sourceId: 'screen:1');

      // 倍率 1 で 4K を送っている → 元は 4K と推定し、1080p 枠へ半分にする。
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 2.0);
      expect(t.vc.screenShareStats!.sample.sourceWidth, 3840);
      expect(t.vc.screenShareStats!.sample.sourceHeight, 2160);

      // 倍率を変えた直後は、送信中の映像がまだ 4K でも推定し直さない（4 倍にしない）。
      now = 500;
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 2.0);

      // 新しい倍率に追いついた（1920x1080）→ 元は 3840x2160 のままで倍率も変わらない。
      frameWidth = 1920;
      frameHeight = 1080;
      now = 2500;
      clearInteractions(t.sender);
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 2.0);
      verifyNever(() => t.sender.setParameters(any()));
      expect(t.vc.screenShareStats!.sample.sourceWidth, 3840);

      // 共有中に 720p へ下げる → 推定済みの元の寸法から 3 倍。
      await t.vc.updateBroadcastSettings(
        const BroadcastSettings(
          screenShareResolution: ScreenShareResolution.p720,
        ),
      );
      expect(t.encoding.scaleResolutionDownBy, 3.0);

      // ウィンドウが縮んで、3 倍で 640x360 → 元は 1920x1080 → 720p 枠へ 1.5 倍。
      frameWidth = 640;
      frameHeight = 360;
      now = 5000;
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 1.5);
    });

    test('full reconnect で送信側が作り直され倍率が外れたら、次の統計で設定し直す', () async {
      final t = setUpSharing();
      when(() => t.sender.getStats()).thenAnswer(
        (_) async => senderStats(sourceWidth: 3840, sourceHeight: 2160),
      );
      await t.vc.startScreenShare(sourceId: 'screen:1');
      await t.vc.debugPollScreenShareStats();
      expect(t.encoding.scaleResolutionDownBy, 2.0);

      // rePublishAllTracks で新しい送信側になる（倍率・ビットレートは公開時の値）。
      final newSender = _MockRtpSender();
      final newEncoding = rtc.RTCRtpEncoding(
        maxBitrate: kDefaultScreenShareBitrateKbps * 1000,
        maxFramerate: kDefaultScreenShareFps,
      );
      when(() => newSender.parameters)
          .thenReturn(rtc.RTCRtpParameters(encodings: [newEncoding]));
      when(() => newSender.setParameters(any())).thenAnswer((_) async => true);
      when(() => newSender.getStats()).thenAnswer(
        (_) async => senderStats(sourceWidth: 3840, sourceHeight: 2160),
      );
      when(() => t.video.sender).thenReturn(newSender);

      await t.vc.debugPollScreenShareStats();

      expect(newEncoding.scaleResolutionDownBy, 2.0);
      verify(() => newSender.setParameters(any())).called(1);
    });

    test('停止すると送信統計を消す', () async {
      final t = setUpSharing();
      when(() => t.sender.getStats()).thenAnswer(
        (_) async => senderStats(sourceWidth: 1920, sourceHeight: 1080),
      );
      await t.vc.startScreenShare(sourceId: 'screen:1');
      await t.vc.debugPollScreenShareStats();
      expect(t.vc.screenShareStats, isNotNull);

      await t.vc.stopScreenShare();

      expect(t.vc.screenShareStats, isNull);
    });

    test('選んだコーデックで、backup codec なしで配信を始める', () async {
      final t = setUpSharing(
        settings: const BroadcastSettings(
          screenShareCodec: ScreenShareCodec.vp9,
        ),
      );
      await t.vc.startScreenShare(sourceId: 'screen:1');
      final captured = verify(
        () => participant.publishVideoTrack(
          any(),
          publishOptions: captureAny(named: 'publishOptions'),
        ),
      ).captured;
      final options = captured.single as lk.VideoPublishOptions;
      expect(options.videoCodec, 'vp9');
      expect(options.backupVideoCodec.enabled, isFalse);
    });
  });

  group('事前取得済み画面共有（Wayland ネイティブポータル）', () {
    test(
      'prepareScreenShare で取得したトラックを startPreparedScreenShare で公開できる',
      () async {
        final video = screenShareVideoTrack();
        final publication = videoPublication('TR_PREPARED', track: video);
        final vc = createController(tracksFactory: (_) async => [video]);
        addTearDown(vc.dispose);
        vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
        stubPublishVideo(publication);
        when(() => participant.videoTrackPublications)
            .thenReturn([publication]);

        final prepared = await vc.prepareScreenShare();
        expect(vc.state.screenShareEnabled, isFalse);

        // 準備後にビットレートを変えても publish 時の最新設定が使われる。
        await vc.updateBroadcastSettings(
          const BroadcastSettings(screenShareBitrateKbps: 6000),
        );
        await vc.startPreparedScreenShare(prepared);

        expect(vc.state.screenShareEnabled, isTrue);
        final captured =
            verify(
                  () => participant.publishVideoTrack(
                    video,
                    publishOptions: captureAny(named: 'publishOptions'),
                  ),
                ).captured.single
                as lk.VideoPublishOptions;
        expect(captured.screenShareEncoding?.maxBitrate, 6000 * 1000);
      },
    );

    test('未接続で startPreparedScreenShare を呼んだらトラックを破棄する', () async {
      final video = screenShareVideoTrack();
      final vc = createController(tracksFactory: (_) async => [video]);
      addTearDown(vc.dispose);

      final prepared = await vc.prepareScreenShare();
      await vc.startPreparedScreenShare(prepared);

      expect(vc.state.screenShareEnabled, isFalse);
      verify(() => video.stop()).called(1);
      verify(() => video.dispose()).called(1);
    });

    test(
      '音声 ON で事前取得したあとに音声 OFF にして開始すると、共有ストリームを壊さず音声だけ止めて映像のみ公開する',
      () async {
        final sharedStream = _FakeMediaStream('shared-wayland-stream');
        final videoMediaTrack = _FakeMediaStreamTrack();
        final audioMediaTrack = _FakeMediaStreamTrack();
        final video = screenShareVideoTrack(
          mediaTrack: videoMediaTrack,
          mediaStream: sharedStream,
        );
        final audio = screenShareAudioTrack(
          mediaTrack: audioMediaTrack,
          mediaStream: sharedStream,
        );
        final videoPub = videoPublication('TR_PREPARED', track: video);
        final vc = createController(
          broadcastSettings: const BroadcastSettings(
            screenShareAudioEnabled: true,
          ),
          tracksFactory: (_) async => [video, audio],
        );
        addTearDown(vc.dispose);
        vc.debugAttachLkRoomForCameraTest(room, matrixRoom: matrixRoom);
        stubPublishVideo(videoPub);
        when(() => participant.videoTrackPublications).thenReturn([videoPub]);

        final prepared = await vc.prepareScreenShare();
        expect(prepared.audioTrack, same(audio));

        // 公開前に「システム音声を共有」を OFF へ切り替える。
        await vc.updateBroadcastSettings(
          const BroadcastSettings(screenShareAudioEnabled: false),
        );
        await vc.startPreparedScreenShare(prepared);

        expect(vc.state.screenShareEnabled, isTrue);
        verify(
          () => participant.publishVideoTrack(
            video,
            publishOptions: any(named: 'publishOptions'),
          ),
        ).called(1);
        verifyNever(
          () => participant.publishAudioTrack(
            any(),
            publishOptions: any(named: 'publishOptions'),
          ),
        );
        expect(audioMediaTrack.stopCount, 1);
        verifyNever(() => audio.stop());
        verifyNever(() => audio.dispose());
        verifyNever(() => video.stop());
        verifyNever(() => video.dispose());
        expect(videoMediaTrack.stopCount, 0);
      },
    );
  });
}
