// WHIP ランタイム (WhipRuntime) のライフサイクルテスト。
//
// サーバーの待受けは「通話中で、タブが開いているか、セッション / 共有が
// 生きている間だけ」。タブを閉じても共有中・共有開始待ち・共有を開始した
// セッションならセッションと待受けを残し、それ以外は閉じる。
// 共有を止めてもセッションは OBS の配信終了まで残る。セッション終了で共有も止まる。
// セッションは偽物 (WhipObservableSession) で駆動する。

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/features/voice/voice_controller.dart';
import 'package:sardry/features/voice/voice_models.dart';
import 'package:sardry/features/voice/voice_providers.dart';
import 'package:sardry/features/voice/whip/whip_models.dart';
import 'package:sardry/features/voice/whip/whip_providers.dart';
import 'package:sardry/features/voice/whip/whip_server.dart';
import 'package:sardry/features/voice/whip/whip_session.dart';

class _MockVoiceController extends Mock implements VoiceController {}

/// mocktail のフォールバック値 (共有ソース)。
class _FallbackWhipSource extends Fake implements WhipScreenShareSource {}

/// 固定の設定を返すプロバイダ (トークン生成と保存を省略する)。
class _FixedWhipConfigNotifier extends WhipConfigNotifier {
  _FixedWhipConfigNotifier(this.config);

  final WhipConfig config;

  @override
  Future<WhipConfig> build() async => config;
}

/// プレビュー設定の可変値 (shared_preferences を呼ばない)。
class _DeferredWhipConfigNotifier extends WhipConfigNotifier {
  _DeferredWhipConfigNotifier(this._completer);

  final Completer<WhipConfig> _completer;

  @override
  Future<WhipConfig> build() => _completer.future;
}

class _MutableWhipConfigNotifier extends WhipConfigNotifier {
  _MutableWhipConfigNotifier(this._config);

  WhipConfig _config;

  @override
  Future<WhipConfig> build() async => _config;

  @override
  Future<void> setPort(int port) async {
    _config = _config.copyWith(port: port);
    state = AsyncData(_config);
  }
}

class _MutableWhipPreviewNotifier extends WhipPreviewSettingsNotifier {
  _MutableWhipPreviewNotifier(this._enabled);

  bool _enabled;

  @override
  Future<bool> build() async => _enabled;

  @override
  Future<void> setEnabled(bool enabled) async {
    _enabled = enabled;
    state = AsyncData(enabled);
  }
}

/// 偽の WHIP セッション。状態の進行と終了を手で駆動する。
class _FakeSession implements WhipObservableSession {
  final StreamController<WhipState> _states =
      StreamController<WhipState>.broadcast();
  final StreamController<WhipPreviewSource?> _previewSources =
      StreamController<WhipPreviewSource?>.broadcast();
  final Completer<void> _done = Completer<void>();

  WhipState _state = const WhipStateIdle();
  WhipEndReason? _endReason;
  bool closed = false;
  bool previewEnabled = false;
  int previewSetCalls = 0;
  Completer<void>? closeGate;

  @override
  String get answerSdp => 'answer-sdp';

  @override
  Stream<WhipState> get states => _states.stream;

  @override
  WhipState get currentState => _state;

  @override
  Future<void> get done => _done.future;

  @override
  WhipEndReason? get endReason => _endReason;

  @override
  bool audioRelayEnabled = true;

  @override
  WhipVideoCodec videoCodec = WhipVideoCodec.h264;

  @override
  String? relaySourceId = 'whip-relay:fake-1';

  @override
  WhipPreviewSource? previewSource;

  @override
  Stream<WhipPreviewSource?> get previewSourceChanges => _previewSources.stream;

  @override
  Future<void> setPreviewEnabled(bool enabled) async {
    previewSetCalls++;
    previewEnabled = enabled;
  }

  void setPreviewSource(WhipPreviewSource? source) {
    previewSource = source;
    if (!_previewSources.isClosed) _previewSources.add(source);
  }

  @override
  Future<WhipRelayStats?> stats() async => const WhipRelayStats(frames: 10);

  int keyFrameRequests = 0;

  @override
  Future<void> requestKeyFrame() async => keyFrameRequests++;

  void emit(WhipState state) {
    _state = state;
    _states.add(state);
  }

  void end(WhipEndReason reason) {
    if (_done.isCompleted) return;
    _endReason = reason;
    emit(WhipStateEnded(reason));
    _done.complete();
  }

  @override
  Future<void> close() async {
    closed = true;
    end(WhipEndReason.stopped);
    final gate = closeGate;
    if (gate != null) await gate.future;
    if (!_previewSources.isClosed) await _previewSources.close();
  }
}

/// 作られたセッションを記録する偽ファクトリ。
class _FakeSessionFactory implements WhipSessionFactory {
  final List<_FakeSession> created = [];

  @override
  Future<WhipServerSession> create(String offerSdp) async {
    final session = _FakeSession();
    created.add(session);
    return session;
  }
}

void main() {
  const token = 'test-token';

  setUpAll(() => registerFallbackValue(_FallbackWhipSource()));

  late ProviderContainer container;
  late StreamController<VoiceCallState> callState;
  late _FakeSessionFactory sessionFactory;
  late _MockVoiceController voiceController;
  late WhipConfig config;

  VoiceCallState call({bool connected = true, bool sharing = false}) =>
      VoiceCallState(
        roomId: '!room:example.org',
        status: connected
            ? VoiceConnectionStatus.connected
            : VoiceConnectionStatus.disconnected,
        screenShareEnabled: sharing,
      );

  /// ランタイムを作る (通話状態は [callState] 経由で流し込む)。
  void setupContainer() {
    config = const WhipConfig(port: 0, token: token);
    sessionFactory = _FakeSessionFactory();
    voiceController = _MockVoiceController();
    when(() => voiceController.stopScreenShare()).thenAnswer((_) async {});
    when(
      () => voiceController.startWhipScreenShare(
        any(),
        sourceName: any(named: 'sourceName'),
      ),
    ).thenAnswer((_) async {});

    container = ProviderContainer(
      overrides: [
        voiceCallStateProvider.overrideWith((ref) => callState.stream),
        whipConfigProvider.overrideWith(() => _FixedWhipConfigNotifier(config)),
        whipPreviewEnabledProvider.overrideWith(
          () => _MutableWhipPreviewNotifier(true),
        ),
        whipSessionFactoryProvider.overrideWithValue(sessionFactory),
        voiceControllerProvider.overrideWithValue(voiceController),
      ],
    );
    addTearDown(container.dispose);
    // 設定を解決してからでないとサーバーが起動できない。
    container.read(whipConfigProvider);
    container.read(whipPreviewEnabledProvider);
  }

  WhipRuntime runtime() => container.read(whipRuntimeProvider.notifier);

  /// 通話状態を流し込んでから、StreamProvider の反映を待つ。
  void pushCall(VoiceCallState state) {
    callState.add(state);
  }

  Future<void> settle() => pumpEventQueue();

  /// ダミーの SDP オファーでセッションを作る (偽ファクトリは中身を見ない)。
  Future<void> postOffer() async {
    final state = container.read(whipRuntimeProvider);
    final port = (state.server as WhipServerListening).port;
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:$port/whip'),
      );
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.headers.contentType = ContentType('application', 'sdp');
      request.write('v=0\r\n');
      final response = await request.close();
      await response.drain<void>();
      expect(response.statusCode, HttpStatus.created);
    } finally {
      client.close(force: true);
    }
    await pumpEventQueue();
  }

  setUp(() async {
    callState = StreamController<VoiceCallState>.broadcast();
    setupContainer();
    await container.read(whipConfigProvider.future);
    // StreamProvider の購読を先に張っておく (broadcast は購読前の値を落ちる)。
    container.listen(voiceCallStateProvider, (previous, next) {});
    pushCall(call());
    await settle();
  });

  tearDown(() async {
    await callState.close();
  });

  ProviderContainer createLocalContainer({
    required StreamController<VoiceCallState> states,
    required WhipConfigNotifier configNotifier,
    _FakeSessionFactory? factory,
  }) {
    final localFactory = factory ?? _FakeSessionFactory();
    final local = ProviderContainer(
      overrides: [
        voiceCallStateProvider.overrideWith((ref) => states.stream),
        whipConfigProvider.overrideWith(() => configNotifier),
        whipPreviewEnabledProvider.overrideWith(
          () => _MutableWhipPreviewNotifier(true),
        ),
        whipSessionFactoryProvider.overrideWithValue(localFactory),
        voiceControllerProvider.overrideWithValue(voiceController),
      ],
    );
    addTearDown(local.dispose);
    return local;
  }

  group('WhipRuntime の待受け', () {
    test('タブを開くと待ち受け、閉じると停止する', () async {
      await runtime().openTab();
      final state = container.read(whipRuntimeProvider);
      expect(state.server, isA<WhipServerListening>());
      expect((state.server as WhipServerListening).port, greaterThan(0));

      await runtime().closeTab();
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerStopped>(),
      );
    });

    test('通話中でないタブ開きでは待受けしない', () async {
      pushCall(call(connected: false));
      await settle();
      await runtime().openTab();
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerStopped>(),
      );
    });

    test('タブを閉じてもセッションが続く間は待受けを残す', () async {
      await runtime().openTab();
      await postOffer();
      expect(sessionFactory.created.length, 1);

      // ハンドオフ (共有を開始してダイアログを閉じた) としてタブを閉じる。
      runtime().beginHandoff();
      await runtime().closeTab();
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerListening>(),
      );
      expect(sessionFactory.created.single.closed, isFalse);
    });

    test('共有しないままタブを閉じるとセッションも閉じる', () async {
      await runtime().openTab();
      await postOffer();
      await runtime().closeTab();

      expect(sessionFactory.created.single.closed, isTrue);
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerStopped>(),
      );
    });

    test('ハンドオフを解除するとタブ外のセッションと待受けを残さない', () async {
      await runtime().openTab();
      await postOffer();
      runtime().beginHandoff();
      await runtime().closeTab();
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerListening>(),
      );
      expect(sessionFactory.created.single.closed, isFalse);

      runtime().releaseHandoff();
      await settle();
      expect(sessionFactory.created.single.closed, isTrue);
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerStopped>(),
      );
    });

    test('通話から抜けるとサーバーとセッションを止める', () async {
      await runtime().openTab();
      await postOffer();
      runtime().beginHandoff();

      pushCall(call(connected: false));
      await settle();

      expect(sessionFactory.created.single.closed, isTrue);
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerStopped>(),
      );
    });
  });

  test('openTab と closeTab を連続してもサーバーを残さない', () async {
    final opening = runtime().openTab();
    final closing = runtime().closeTab();
    await Future.wait([opening, closing]);
    await settle();
    expect(
      container.read(whipRuntimeProvider).server,
      isA<WhipServerStopped>(),
    );
  });

  test('プロバイダ破棄で待受けサーバーも停止する', () async {
    await runtime().openTab();
    final listening =
        container.read(whipRuntimeProvider).server as WhipServerListening;
    final probe = HttpClient();
    addTearDown(() => probe.close(force: true));
    container.dispose();
    await pumpEventQueue(times: 50);
    await expectLater(
      probe
          .openUrl('POST', Uri.parse('http://127.0.0.1:${listening.port}/whip'))
          .then((request) => request.close()),
      throwsA(isA<SocketException>()),
    );
  });

  test('タブを開いた後に設定が読み込まれてもサーバーを起動する', () async {
    final states = StreamController<VoiceCallState>.broadcast();
    addTearDown(states.close);
    final configCompleter = Completer<WhipConfig>();
    final local = createLocalContainer(
      states: states,
      configNotifier: _DeferredWhipConfigNotifier(configCompleter),
    );
    local.listen(voiceCallStateProvider, (_, _) {});
    states.add(call());
    await settle();
    await local.read(whipRuntimeProvider.notifier).openTab();
    expect(local.read(whipRuntimeProvider).server, isA<WhipServerStopped>());

    configCompleter.complete(const WhipConfig(port: 0, token: token));
    await pumpEventQueue();
    expect(local.read(whipRuntimeProvider).server, isA<WhipServerListening>());
    await local.read(whipRuntimeProvider.notifier).closeTab();
    expect(local.read(whipRuntimeProvider).server, isA<WhipServerStopped>());
  });

  test('起動失敗後にポートが変わると待受けを再試行する', () async {
    final states = StreamController<VoiceCallState>.broadcast();
    addTearDown(states.close);
    final squatter = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(squatter.close);
    final configNotifier = _MutableWhipConfigNotifier(
      WhipConfig(port: squatter.port, token: token),
    );
    final local = createLocalContainer(
      states: states,
      configNotifier: configNotifier,
    );
    local.listen(voiceCallStateProvider, (_, _) {});
    await local.read(whipConfigProvider.future);
    states.add(call());
    await settle();
    expect(local.read(voiceCallStateProvider).value?.isActive, isTrue);
    await local.read(whipRuntimeProvider.notifier).openTab();
    expect(
      local.read(whipRuntimeProvider).server,
      isA<WhipServerStartFailed>(),
    );

    await squatter.close();
    await configNotifier.setPort(0);
    await pumpEventQueue();
    expect(local.read(whipRuntimeProvider).server, isA<WhipServerListening>());
    await local.read(whipRuntimeProvider.notifier).closeTab();
  });

  group('WhipRuntime のセッション共有', () {
    test('リレーがあれば共有を開始でき、配信中でなくてもソースは返す', () async {
      await runtime().openTab();
      await postOffer();
      final handle = runtime().shareSource;
      expect(handle, isNotNull);
      expect(handle!.sourceId, 'whip-relay:fake-1');
      expect(handle.codec, WhipVideoCodec.h264);
      expect(handle.hasAudio, isTrue);

      await runtime().startShare(voiceController, sourceName: 'OBS (WHIP)');
      verify(
        () => voiceController.startWhipScreenShare(
          any(that: isA<WhipScreenShareSource>()),
          sourceName: 'OBS (WHIP)',
        ),
      ).called(1);
    });

    test('セッション終了で共有も止まり、終了理由が状態に出る', () async {
      await runtime().openTab();
      await postOffer();
      await runtime().startShare(voiceController);
      // 共有を開始したダイアログを閉じた状態 (タブは閉じるが共有は続く)。
      await runtime().closeTab();
      pushCall(call(sharing: true));
      await settle();

      sessionFactory.created.single.end(WhipEndReason.clientClosed);
      await pumpEventQueue();

      verify(() => voiceController.stopScreenShare()).called(1);
      final state = container.read(whipRuntimeProvider);
      expect(state.endedReason, WhipEndReason.clientClosed);
      expect(state.endedSeq, 1);
      expect(state.session, isNull);
      // タブも閉じていて共有も止まったので待受けも停止する。
      expect(state.server, isA<WhipServerStopped>());
    });

    test('終了処理中に新しいセッションを採用しても新しいセッションの状態を消さない', () async {
      await runtime().openTab();
      await postOffer();
      final first = sessionFactory.created.single;
      final stopStarted = Completer<void>();
      final stopGate = Completer<void>();
      when(() => voiceController.stopScreenShare()).thenAnswer((_) async {
        if (!stopStarted.isCompleted) stopStarted.complete();
        await stopGate.future;
      });
      await runtime().startShare(voiceController);
      first.end(WhipEndReason.clientClosed);
      await stopStarted.future;

      await postOffer();
      final second = sessionFactory.created.last;
      expect(second, isNot(same(first)));
      expect(first.closed, isTrue);

      stopGate.complete();
      await pumpEventQueue();
      expect(container.read(whipRuntimeProvider).session, isA<WhipStateIdle>());
      expect(second.closed, isFalse);
    });

    test('キーフレーム要求をセッションへ転送する', () async {
      await runtime().openTab();
      await postOffer();
      await runtime().requestKeyFrame();
      expect(sessionFactory.created.single.keyFrameRequests, 1);
    });

    test('セッションの状態変化がランタイム状態へ伝わる', () async {
      await runtime().openTab();
      await postOffer();
      final session = sessionFactory.created.single;
      session.emit(
        const WhipStateStreaming(
          width: 1920,
          height: 1080,
          codec: WhipVideoCodec.h264,
          hasAudio: true,
        ),
      );
      await pumpEventQueue();
      expect(container.read(whipRuntimeProvider).canStartShare, isTrue);
    });

    test('共有停止 (画面共有ボタン) 後、タブで再共有できる', () async {
      await runtime().openTab();
      await postOffer();
      await runtime().startShare(voiceController);

      // 通話画面で共有を止めた状態を流す。
      pushCall(call(sharing: true));
      await settle();
      pushCall(call(sharing: false));
      await settle();

      // タブが開いたままなのでセッションと待受けは残る。
      expect(sessionFactory.created.single.closed, isFalse);
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerListening>(),
      );

      await runtime().startShare(voiceController);
      verify(
        () => voiceController.startWhipScreenShare(
          any(),
          sourceName: any(named: 'sourceName'),
        ),
      ).called(2);
    });

    test('タブを閉じたあと共有を止めてもセッションは OBS の配信終了まで残る', () async {
      await runtime().openTab();
      await postOffer();
      await runtime().startShare(voiceController);
      // 共有を開始してダイアログを閉じ、通話画面で共有だけを止めた状態。
      await runtime().closeTab();
      pushCall(call(sharing: true));
      await settle();
      pushCall(call(sharing: false));
      await settle();

      expect(sessionFactory.created.single.closed, isFalse);
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerListening>(),
      );

      // OBS が配信をやめたらセッションも待受けも止まる。
      sessionFactory.created.single.end(WhipEndReason.clientClosed);
      await pumpEventQueue();
      expect(sessionFactory.created.single.closed, isTrue);
      expect(
        container.read(whipRuntimeProvider).server,
        isA<WhipServerStopped>(),
      );
    });
  });

  group('WhipRuntime のセッション採用と破棄の競合', () {
    test('破棄処理中に採用されたセッションは破棄後に閉じられインストールされない', () async {
      await runtime().openTab();
      await postOffer();
      final first = sessionFactory.created.single;
      final gate = Completer<void>();
      first.closeGate = gate;
      final second = _FakeSession();
      final adopting = runtime().debugAdoptSessionForTest(second);
      await settle();

      container.dispose();
      gate.complete();
      final adopted = await adopting;
      await settle();
      expect(adopted, isFalse);
      expect(first.closed, isTrue);
      expect(second.closed, isTrue);
    });
  });

  group('WhipRuntime のプレビュー参照カウント', () {
    test('プレビューオーナーの参照カウントでデコードを切り替える', () async {
      await runtime().openTab();
      await postOffer();
      final session = sessionFactory.created.single;
      await pumpEventQueue();

      expect(session.previewSetCalls, 0);

      final owner1 = Object();
      final owner2 = Object();
      runtime().acquirePreview(owner1);
      runtime().acquirePreview(owner1);
      await pumpEventQueue();
      expect(session.previewSetCalls, 1);
      expect(session.previewEnabled, isTrue);

      runtime().acquirePreview(owner2);
      await pumpEventQueue();
      expect(session.previewSetCalls, 1);

      runtime().releasePreview(owner1);
      await pumpEventQueue();
      expect(session.previewSetCalls, 1);
      expect(session.previewEnabled, isTrue);

      runtime().releasePreview(owner2);
      await pumpEventQueue();
      expect(session.previewSetCalls, 2);
      expect(session.previewEnabled, isFalse);
    });

    test('プレビュー設定をオフにするとオーナーが残っていても無効化する', () async {
      await runtime().openTab();
      await postOffer();
      final session = sessionFactory.created.single;
      final owner = Object();
      runtime().acquirePreview(owner);
      await pumpEventQueue();
      expect(session.previewEnabled, isTrue);

      await container
          .read(whipPreviewEnabledProvider.notifier)
          .setEnabled(false);
      await pumpEventQueue();
      expect(session.previewSetCalls, 2);
      expect(session.previewEnabled, isFalse);

      await container
          .read(whipPreviewEnabledProvider.notifier)
          .setEnabled(true);
      await pumpEventQueue();
      expect(session.previewSetCalls, 3);
      expect(session.previewEnabled, isTrue);
    });

    test('セッション adoption 中のオーナーは新しいセッションへ適用する', () async {
      final owner = Object();
      runtime().acquirePreview(owner);
      await runtime().openTab();
      await postOffer();
      await pumpEventQueue();

      expect(sessionFactory.created.single.previewSetCalls, 1);
      expect(sessionFactory.created.single.previewEnabled, isTrue);
    });

    test('プレビュートラックがランタイム状態へ伝わる', () async {
      await runtime().openTab();
      await postOffer();
      final session = sessionFactory.created.single;
      session.setPreviewSource(const WhipPreviewSource(trackId: 'track-video'));
      await pumpEventQueue();
      expect(
        container.read(whipRuntimeProvider).previewSource?.trackId,
        'track-video',
      );

      session.setPreviewSource(null);
      await pumpEventQueue();
      expect(container.read(whipRuntimeProvider).previewSource, isNull);
    });

    test('共有中はランタイム状態の shareActive が立つ', () async {
      await runtime().openTab();
      await postOffer();
      await runtime().startShare(voiceController);
      expect(container.read(whipRuntimeProvider).shareActive, isTrue);

      pushCall(call(sharing: true));
      await settle();
      pushCall(call(sharing: false));
      await settle();
      expect(container.read(whipRuntimeProvider).shareActive, isFalse);
    });
  });
}
