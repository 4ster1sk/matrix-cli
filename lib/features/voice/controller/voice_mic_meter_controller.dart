// マイクの入力レベル（マイクテスト・VAD）の計測とメーターの管理。

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../../core/logging.dart';
import '../android_recording.dart';
import '../audio_backend.dart';
import '../audio_settings.dart';
import '../vad_gate.dart';
import 'voice_capture.dart';

// コンストラクタの引数名を読みやすい公開名に保つため、private フィールドへの
// 代入には initializing formal を使わない。
// ignore_for_file: prefer_initializing_formals

/// マイクの入力レベルを測り、VAD ゲートとマイクテストを制御する。
///
/// `VoiceController` の設定・通話状態はコールバック経由で毎回参照し、キャッシュしない
/// （設定変更やミュートの反映タイミングを元実装と同じに保つため）。
/// 送信状態・発話表示の更新は `onTransmitStateChanged` と `onSpeakingChanged` に委ねる。
class VoiceMicMeterController {
  VoiceMicMeterController({
    required AudioSettings Function() settings,
    required bool Function() isNeeded,
    required bool Function() isTransmitting,
    required void Function() onTransmitStateChanged,
    required void Function() onSpeakingChanged,
    Future<bool> Function(bool keep)? setKeepRecording,
    bool? isAndroid,
    @visibleForTesting MicLevelMeterFactory? meterFactory,
  }) : _settings = settings,
       _isNeeded = isNeeded,
       _isTransmitting = isTransmitting,
       _onTransmitStateChanged = onTransmitStateChanged,
       _onSpeakingChanged = onSpeakingChanged,
       _keepRecordingRequester = setKeepRecording ?? setAndroidKeepRecording,
       _isAndroid = isAndroid,
       _meterFactory =
           meterFactory ??
           ((options, onLevel) => _MicLevelMeter(options, onLevel)),
       _gate = VadGate(thresholdDb: settings().vadThresholdDb);

  final AudioSettings Function() _settings;

  /// 通話中でメーターが必要か（マイクがあり、ミュート・スピーカーミュートされていない）。
  final bool Function() _isNeeded;
  final bool Function() _isTransmitting;
  final void Function() _onTransmitStateChanged;
  final void Function() _onSpeakingChanged;
  final Future<bool> Function(bool keep) _keepRecordingRequester;
  final bool? _isAndroid;
  final MicLevelMeterFactory _meterFactory;

  bool get _android => _isAndroid ?? Platform.isAndroid;

  final _level = StreamController<double>.broadcast();

  /// マイクの入力レベル（dBFS、-100〜0）。マイクテスト中か VAD 動作中だけ流れる。
  Stream<double> get inputLevelDb => _level.stream;

  final VadGate _gate;
  MicLevelMeter? _meter;
  bool _micTest = false;
  bool _meterUnavailable = false;
  double _lastLevelDb = kSilenceDb;
  Timer? _meterWatchdog;

  /// メーターのレベルが途中で途絶えた。メーターを作り直すまで VAD は「常に開」にする。
  bool _meterStalled = false;

  /// Android で録音の継続を要求しているか。
  bool _keepingRecording = false;

  /// 録音継続要求の世代。false 要求で進め、in-flight の古い true を無効化する。
  int _keepRecordingGeneration = 0;

  bool _disposed = false;

  bool get micTestRunning => _micTest;

  /// 最後に測った入力レベル（dBFS）。
  double get lastLevelDb => _lastLevelDb;

  /// VAD ゲートが開いているか（メーターが使えない環境では常に開）。
  ///
  /// 入力モード（VAD / PTT）との合成は呼び出し側で行う。
  bool get vadGateOpen => _gate.isOpen || _meterUnavailable;

  set vadThresholdDb(double db) {
    _gate.thresholdDb = db;
  }

  /// デバイス切り替えなどでサンプルが途切れたときにゲートを閉じる。
  void resetGate() => _gate.reset();

  /// 設定画面のマイクテストを始める（通話していなくても使える）。
  Future<void> startMicTest() async {
    if (!audioBackendAvailable) return;
    _micTest = true;
    await update();
  }

  Future<void> stopMicTest() async {
    _micTest = false;
    await update();
  }

  bool get _meterNeeded {
    if (_micTest) return true;
    return _isNeeded();
  }

  Future<void> update() async {
    if (_meterNeeded) {
      if (_meter == null) await _startMeter();
    } else {
      await stop();
    }
  }

  Future<void> restart() async {
    if (_meter == null) return;
    await stop();
    await update();
  }

  Future<void> _startMeter() async {
    final meter = _meterFactory(
      buildMeterCaptureOptions(_settings()),
      _onLevel,
    );
    _meter = meter;
    _meterWatchdog?.cancel();
    _meterStalled = false;
    await _setKeepRecording(true);
    if (!identical(_meter, meter)) return;
    // SardryAudioDiag: 一時的な診断ログ。
    unawaited(logAndroidAudioDiag('meter start begin'));
    try {
      await meter.start();
      unawaited(logAndroidAudioDiag('meter start end'));
    } on Object {
      unawaited(logAndroidAudioDiag('meter start failed'));
      if (identical(_meter, meter)) {
        _meter = null;
        if (_keepingRecording) await _setKeepRecording(false);
      }
      _setMeterUnavailable(true);
      return;
    }
    if (!identical(_meter, meter)) {
      await meter.stop();
      return;
    }
    // 録音開始前に要求が通らなかった場合、録音開始後にもう一度要求する。
    if (!_keepingRecording) {
      await _setKeepRecording(true);
      if (!identical(_meter, meter)) {
        await meter.stop();
        return;
      }
    }
    // フレームが一定時間届かなければ、この環境ではメーターが使えないとみなす。
    // 届いたあとで途絶えた場合も同じ（ゲートが閉じたまま開かなくなるのを防ぐ）。
    final startedMs = DateTime.now().millisecondsSinceEpoch;
    _meterWatchdog = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!identical(_meter, meter)) {
        timer.cancel();
        return;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!meter.receivedFrame) {
        if (now - startedMs >= kMeterStallTimeoutMs) _setMeterUnavailable(true);
        return;
      }
      if (!_meterStalled &&
          meterStalled(lastFrameMs: meter.lastFrameMs, nowMs: now)) {
        _meterStalled = true;
        log('voice').warning('入力レベルが途絶えたため、入力感度の判定をやめて常に送信します');
        _setMeterUnavailable(true);
      }
    });
  }

  /// Android: メーターを動かしている間は録音を止めないよう WebRTC に頼む。
  Future<void> _setKeepRecording(bool keep) async {
    if (!_android) return;
    if (keep) {
      // 要求が成功したときだけ継続中とみなす。失敗したら次回再試行できるよう
      // false のままにする。false 要求で世代が進んだ場合は古い結果を無視する。
      if (_keepingRecording) return;
      final generation = _keepRecordingGeneration;
      // SardryAudioDiag: 一時的な診断ログ。
      unawaited(
        logAndroidAudioDiag(
          'keepRecording request enabled=true gen=$generation',
        ),
      );
      try {
        final ok = await _keepRecordingRequester(true);
        // SardryAudioDiag: 一時的な診断ログ。
        unawaited(
          logAndroidAudioDiag(
            'keepRecording result enabled=true ok=$ok gen=$generation '
            'currentGen=$_keepRecordingGeneration',
          ),
        );
        if (ok && generation == _keepRecordingGeneration) {
          _keepingRecording = true;
        }
      } on Object catch (e, s) {
        // SardryAudioDiag: 一時的な診断ログ。
        unawaited(
          logAndroidAudioDiag('keepRecording result enabled=true exception=$e'),
        );
        log('voice').warning('録音の継続を要求できません（keep=$keep）', e, s);
      }
      return;
    }
    _keepRecordingGeneration++;
    _keepingRecording = false;
    // SardryAudioDiag: 一時的な診断ログ。
    unawaited(
      logAndroidAudioDiag(
        'keepRecording request enabled=false gen=$_keepRecordingGeneration',
      ),
    );
    try {
      final ok = await _keepRecordingRequester(false);
      // SardryAudioDiag: 一時的な診断ログ。
      unawaited(
        logAndroidAudioDiag(
          'keepRecording result enabled=false ok=$ok '
          'gen=$_keepRecordingGeneration',
        ),
      );
    } on Object catch (e, s) {
      // SardryAudioDiag: 一時的な診断ログ。
      unawaited(
        logAndroidAudioDiag('keepRecording result enabled=false exception=$e'),
      );
      log('voice').warning('録音の継続を要求できません（keep=$keep）', e, s);
    }
  }

  Future<void> stop() async {
    _meterWatchdog?.cancel();
    _meterWatchdog = null;
    final m = _meter;
    _meter = null;
    _lastLevelDb = kSilenceDb;
    _meterStalled = false;
    if (m != null) {
      // SardryAudioDiag: 一時的な診断ログ。
      unawaited(logAndroidAudioDiag('meter stop begin'));
    }
    await m?.stop();
    if (m != null) {
      // SardryAudioDiag: 一時的な診断ログ。
      unawaited(logAndroidAudioDiag('meter stop end'));
    }
    // 新しいメーターがすぐ作られていれば、録音の要求はそのまま続ける。
    if (_meter == null) await _setKeepRecording(false);
  }

  void _setMeterUnavailable(bool v) {
    if (_meterUnavailable == v) return;
    _meterUnavailable = v;
    _onTransmitStateChanged();
  }

  int _lastLevelEmitMs = 0;
  int _lastSpeakingRebuildMs = 0;

  void _onLevel(double db) {
    final wasAbove = _lastLevelDb >= _settings().vadThresholdDb;
    _lastLevelDb = db;
    final isAbove = db >= _settings().vadThresholdDb;
    if (_meterUnavailable && !_meterStalled) _setMeterUnavailable(false);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastLevelEmitMs >= 50 && !_level.isClosed) {
      _lastLevelEmitMs = now;
      _level.add(db);
    }
    if (_gate.feed(db, now)) {
      _onTransmitStateChanged();
    } else if (_isTransmitting() &&
        wasAbove != isAbove &&
        now - _lastSpeakingRebuildMs >= 80) {
      _lastSpeakingRebuildMs = now;
      _onSpeakingChanged();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _micTest = false;
    await stop();
    if (!_level.isClosed) await _level.close();
  }
}

/// 入力レベルを計測するメーターの実装（テストで差し替え可能）。
abstract interface class MicLevelMeter {
  bool get receivedFrame;
  int? get lastFrameMs;
  Future<void> start();
  Future<void> stop();
}

/// [MicLevelMeter] を生成するファクトリ。
typedef MicLevelMeterFactory = MicLevelMeter Function(
  lk.AudioCaptureOptions options,
  void Function(double db) onLevel,
);

/// 送信には使わないメーター専用のマイクトラック。
class _MicLevelMeter implements MicLevelMeter {
  _MicLevelMeter(this.options, this.onLevel);

  final lk.AudioCaptureOptions options;
  final void Function(double db) onLevel;
  lk.LocalAudioTrack? _track;
  lk.CancelListenFunc? _cancel;
  @override
  bool receivedFrame = false;

  /// 最後にフレームが届いた時刻（ms）。
  @override
  int? lastFrameMs;
  bool _stopped = false;

  @override
  Future<void> start() async {
    final track = await lk.LocalAudioTrack.create(options);
    if (_stopped) {
      await track.stop();
      return;
    }
    _track = track;
    await track.start();
    _cancel = track.addAudioRenderer(
      options: const lk.AudioRendererOptions(
        sampleRate: 16000,
        channels: 1,
        format: lk.AudioFormat.Int16,
      ),
      onFrame: (frame) {
        if (_stopped) return;
        receivedFrame = true;
        lastFrameMs = DateTime.now().millisecondsSinceEpoch;
        onLevel(
          frame.format == lk.AudioFormat.Float32
              ? float32RmsDb(frame.data)
              : pcm16RmsDb(frame.data),
        );
      },
    );
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    try {
      await _cancel?.call();
    } on Object {
      // 既に止まっている。
    }
    _cancel = null;
    try {
      await _track?.stop();
    } on Object {
      // 既に止まっている。
    }
    _track = null;
  }
}
