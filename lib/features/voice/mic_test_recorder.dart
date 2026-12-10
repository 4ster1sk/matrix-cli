// 音声設定の「10秒録音テスト」の録音バッファ・WAV エンコード・再生制御。
//
// _MicLevelMeter（addAudioRenderer）から届く PCM フレームを最大 10 秒ぶん溜め、
// 標準 WAV にエンコードしてローカル再生する。
// テストしやすいように、WAV 生成・状態遷移は Flutter 非依存の純粋な Dart で実装し、
// 再生バックエンドは [MicTestAudioPlayer] で差し替えられるようにしている。

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// マイクテストのフェーズ。
enum MicTestPhase { idle, recording, playing }

/// マイクテストの状態。
@immutable
class MicTestState {
  const MicTestState({
    this.phase = MicTestPhase.idle,
    this.elapsedMs = 0,
    this.recordedMs = 0,
    this.maxDurationMs = 10000,
    this.hasRecording = false,
    this.error,
  });

  final MicTestPhase phase;

  /// 録音中または再生中の経過時間（ミリ秒）。
  final int elapsedMs;

  /// 録音済みデータの長さ（ミリ秒）。
  final int recordedMs;

  /// 最大録音時間（ミリ秒）。
  final int maxDurationMs;

  /// 再生可能な録音データがあるか。
  final bool hasRecording;

  /// 録音・再生に失敗したときのメッセージ。
  final String? error;

  bool get isRecording => phase == MicTestPhase.recording;
  bool get isPlaying => phase == MicTestPhase.playing;

  /// プログレスバー用の進捗（0.0〜1.0）。
  double get progress {
    final total = isPlaying ? recordedMs : maxDurationMs;
    if (total <= 0) return 0;
    return (elapsedMs / total).clamp(0.0, 1.0);
  }

  MicTestState copyWith({
    MicTestPhase? phase,
    int? elapsedMs,
    int? recordedMs,
    int? maxDurationMs,
    bool? hasRecording,
    String? error,
    bool clearError = false,
  }) => MicTestState(
    phase: phase ?? this.phase,
    elapsedMs: elapsedMs ?? this.elapsedMs,
    recordedMs: recordedMs ?? this.recordedMs,
    maxDurationMs: maxDurationMs ?? this.maxDurationMs,
    hasRecording: hasRecording ?? this.hasRecording,
    error: clearError ? null : (error ?? this.error),
  );

  @override
  bool operator ==(Object other) =>
      other is MicTestState &&
      other.phase == phase &&
      other.elapsedMs == elapsedMs &&
      other.recordedMs == recordedMs &&
      other.maxDurationMs == maxDurationMs &&
      other.hasRecording == hasRecording &&
      other.error == error;

  @override
  int get hashCode => Object.hash(
    phase,
    elapsedMs,
    recordedMs,
    maxDurationMs,
    hasRecording,
    error,
  );
}

/// 32bit float リトルエンディアン PCM を 16bit 符号付きリトルエンディアン PCM に変換する。
Uint8List float32ToPcm16(Uint8List floatBytes) {
  final sampleCount = floatBytes.lengthInBytes ~/ 4;
  final out = Uint8List(sampleCount * 2);
  if (sampleCount == 0) return out;
  final src = ByteData.sublistView(floatBytes);
  final dst = ByteData.sublistView(out);
  for (var i = 0; i < sampleCount; i++) {
    final raw = src.getFloat32(i * 4, Endian.little);
    final s = raw.isNaN ? 0.0 : raw.clamp(-1.0, 1.0);
    final v = (s * 32767.0).round().clamp(-32768, 32767);
    dst.setInt16(i * 2, v, Endian.little);
  }
  return out;
}

/// 16bit リトルエンディアン PCM データに RIFF/WAVE ヘッダ（44 バイト）を付けて返す。
Uint8List encodeWavPcm16(
  Uint8List pcmBytes, {
  required int sampleRate,
  required int channels,
}) {
  const bitsPerSample = 16;
  final blockAlign = channels * (bitsPerSample ~/ 8);
  final byteRate = sampleRate * blockAlign;
  final dataSize = blockAlign > 0
      ? (pcmBytes.lengthInBytes ~/ blockAlign) * blockAlign
      : pcmBytes.lengthInBytes;
  final out = Uint8List(44 + dataSize);
  final b = ByteData.sublistView(out);

  // "RIFF"
  out.setRange(0, 4, const [0x52, 0x49, 0x46, 0x46]);
  b.setUint32(4, 36 + dataSize, Endian.little);
  // "WAVE"
  out.setRange(8, 12, const [0x57, 0x41, 0x56, 0x45]);
  // "fmt "
  out.setRange(12, 16, const [0x66, 0x6D, 0x74, 0x20]);
  b.setUint32(16, 16, Endian.little); // PCM fmt chunk size
  b.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
  b.setUint16(22, channels, Endian.little);
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, byteRate, Endian.little);
  b.setUint16(32, blockAlign, Endian.little);
  b.setUint16(34, bitsPerSample, Endian.little);
  // "data"
  out.setRange(36, 40, const [0x64, 0x61, 0x74, 0x61]);
  b.setUint32(40, dataSize, Endian.little);
  if (dataSize > 0) {
    out.setRange(44, 44 + dataSize, pcmBytes);
  }
  return out;
}

/// WAV データを再生するバックエンド（テスト時は差し替える）。
abstract class MicTestAudioPlayer {
  /// [wavBytes] を再生し、完了するまで待つ。途中で [stop] された場合は正常終了する。
  Future<void> play(Uint8List wavBytes);

  /// 再生中なら停止する。
  Future<void> stop();

  /// リソース（一時ファイルなど）を解放する。
  Future<void> dispose();
}

/// OS 標準の音声再生コマンドを使って WAV を再生する実装。
///
/// - Linux: `pw-play` → `paplay` → `aplay` の順に試す
/// - macOS: `afplay`
/// - Windows: PowerShell の `Media.SoundPlayer`
/// - その他（Android 等）: 未対応エラーを返す
class ProcessMicTestAudioPlayer implements MicTestAudioPlayer {
  Process? _process;
  File? _tempFile;
  int _sessionId = 0;

  @override
  Future<void> play(Uint8List wavBytes) async {
    final session = ++_sessionId;
    await _stopCurrentProcess();
    if (session != _sessionId) return;

    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'matrix_voice_mic_test_${DateTime.now().microsecondsSinceEpoch}_$session.wav',
    );
    await file.writeAsBytes(wavBytes, flush: true);
    if (session != _sessionId) {
      await _deleteTempFile(file);
      return;
    }
    _tempFile = file;

    try {
      final process = await _startPlayerProcess(file.path);
      unawaited(process.stdout.drain<void>().catchError((Object _) {}));
      unawaited(process.stderr.drain<void>().catchError((Object _) {}));
      if (session != _sessionId) {
        await _killAndWait(process);
        return;
      }
      _process = process;
      final code = await process.exitCode;
      if (identical(_process, process)) _process = null;
      if (session == _sessionId && code != 0) {
        throw StateError('音声再生コマンドが異常終了しました（終了コード: $code）');
      }
    } finally {
      await _deleteTempFile(file);
    }
  }

  Future<Process> _startPlayerProcess(String path) async {
    if (Platform.isLinux) {
      final candidates = <(String, List<String>)>[
        ('pw-play', [path]),
        ('paplay', [path]),
        ('aplay', ['-q', path]),
      ];
      for (final (exe, args) in candidates) {
        try {
          return await Process.start(exe, args);
        } on ProcessException {
          continue;
        }
      }
      throw StateError('音声再生コマンド（pw-play / paplay / aplay）が見つかりません');
    }
    if (Platform.isMacOS) {
      return Process.start('afplay', [path]);
    }
    if (Platform.isWindows) {
      final escaped = path.replaceAll("'", "''");
      return Process.start('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "(New-Object System.Media.SoundPlayer '$escaped').PlaySync()",
      ]);
    }
    throw UnsupportedError('このプラットフォームでは録音再生テストに未対応です');
  }

  Future<void> _killAndWait(Process process) async {
    process.kill();
    try {
      await process.exitCode.timeout(const Duration(seconds: 1));
    } on Object {
      // 既に終了している。
    }
  }

  Future<void> _stopCurrentProcess() async {
    final p = _process;
    _process = null;
    if (p != null) {
      await _killAndWait(p);
    }
    final f = _tempFile;
    _tempFile = null;
    if (f != null) await _deleteTempFile(f);
  }

  @override
  Future<void> stop() async {
    _sessionId++;
    await _stopCurrentProcess();
  }

  Future<void> _deleteTempFile(File file) async {
    if (identical(_tempFile, file)) _tempFile = null;
    try {
      if (await file.exists()) await file.delete();
    } on Object {
      // 削除済み。
    }
  }

  @override
  Future<void> dispose() => stop();
}

/// 10 秒録音 → 自動再生のステートマシン。
class MicTestRecorder {
  MicTestRecorder({
    MicTestAudioPlayer? player,
    this.maxDurationMs = 10000,
    int Function()? nowMs,
  }) : _player = player ?? ProcessMicTestAudioPlayer(),
       _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _state = MicTestState(maxDurationMs: maxDurationMs);

  final MicTestAudioPlayer _player;
  final int maxDurationMs;
  final int Function() _nowMs;

  final _controller = StreamController<MicTestState>.broadcast();
  MicTestState _state;
  MicTestState get state => _state;
  Stream<MicTestState> get stateStream => _controller.stream;

  // バックエンドが渡すフレームバッファを再利用しても壊れないようコピー保持する。
  final BytesBuilder _pcmBuffer = BytesBuilder();
  int _sampleRate = 16000;
  int _channels = 1;
  Uint8List? _recordedWav;
  int _recordedDurationMs = 0;

  int _phaseStartMs = 0;
  Timer? _tickTimer;
  int _opGeneration = 0;
  bool _disposed = false;

  void _emit(MicTestState next) {
    if (_disposed || _state == next) return;
    _state = next;
    if (!_controller.isClosed) _controller.add(next);
  }

  /// 録音を開始する（最大 [maxDurationMs] ミリ秒）。
  Future<void> startRecording() async {
    if (_disposed) return;
    final gen = ++_opGeneration;
    _stopTick();
    await _player.stop();
    if (_disposed || gen != _opGeneration) return;

    _pcmBuffer.clear();
    _recordedWav = null;
    _recordedDurationMs = 0;
    _sampleRate = 16000;
    _channels = 1;
    _phaseStartMs = _nowMs();
    _emit(
      MicTestState(
        phase: MicTestPhase.recording,
        elapsedMs: 0,
        recordedMs: 0,
        maxDurationMs: maxDurationMs,
        hasRecording: false,
      ),
    );
    _tickTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) => _onRecordTick(gen),
    );
  }

  /// 録音中に PCM 16bit フレームを追加する。
  void addPcm16Frame(
    Uint8List pcm16Bytes, {
    required int sampleRate,
    required int channels,
  }) {
    if (_disposed || !_state.isRecording || pcm16Bytes.isEmpty) return;
    final sr = sampleRate > 0 ? sampleRate : 16000;
    final ch = channels > 0 ? channels : 1;
    if (_pcmBuffer.isEmpty) {
      _sampleRate = sr;
      _channels = ch;
    } else if (sr != _sampleRate || ch != _channels) {
      // 録音中にフォーマットが変わったフレームは波形破損を防ぐため無視する。
      return;
    }

    final blockAlign = _channels * 2;
    final alignedLen = (pcm16Bytes.length ~/ blockAlign) * blockAlign;
    if (alignedLen <= 0) return;

    final bytesPerSecond = _sampleRate * blockAlign;
    final maxBytes =
        (((bytesPerSecond * maxDurationMs) ~/ 1000) ~/ blockAlign) * blockAlign;
    final remaining = maxBytes - _pcmBuffer.length;
    if (remaining <= 0) {
      unawaited(stopRecordingAndPlay());
      return;
    }
    if (alignedLen <= remaining) {
      _pcmBuffer.add(
        alignedLen == pcm16Bytes.length
            ? pcm16Bytes
            : Uint8List.sublistView(pcm16Bytes, 0, alignedLen),
      );
      if (_pcmBuffer.length >= maxBytes) {
        unawaited(stopRecordingAndPlay());
      }
    } else {
      _pcmBuffer.add(Uint8List.sublistView(pcm16Bytes, 0, remaining));
      unawaited(stopRecordingAndPlay());
    }
  }

  void _onRecordTick(int gen) {
    if (_disposed || gen != _opGeneration || !_state.isRecording) return;
    final elapsed = (_nowMs() - _phaseStartMs).clamp(0, maxDurationMs);
    if (elapsed >= maxDurationMs) {
      unawaited(stopRecordingAndPlay());
      return;
    }
    _emit(_state.copyWith(elapsedMs: elapsed));
  }

  /// 録音を終了し、録音した音声をそのまま再生する。
  Future<void> stopRecordingAndPlay() async {
    if (_disposed || !_state.isRecording) return;
    final gen = ++_opGeneration;
    _stopTick();
    final pcm = _pcmBuffer.takeBytes();
    if (pcm.isEmpty) {
      _emit(
        MicTestState(
          phase: MicTestPhase.idle,
          elapsedMs: 0,
          recordedMs: 0,
          maxDurationMs: maxDurationMs,
          hasRecording: false,
          error: 'マイクから音声フレームを取得できませんでした',
        ),
      );
      return;
    }
    final bytesPerSecond = _sampleRate * _channels * 2;
    final durationMs = bytesPerSecond > 0
        ? ((pcm.length * 1000) / bytesPerSecond).round().clamp(1, maxDurationMs)
        : (_nowMs() - _phaseStartMs).clamp(1, maxDurationMs);
    final wav = encodeWavPcm16(
      pcm,
      sampleRate: _sampleRate,
      channels: _channels,
    );
    _recordedWav = wav;
    _recordedDurationMs = durationMs;
    // 同期的に recording から離脱させ、再入による空バッファ上書きを防ぐ。
    await _playWav(wav, gen);
  }

  /// 録音済みの音声をもう一度再生する。
  Future<void> replay() async {
    if (_disposed) return;
    final wav = _recordedWav;
    if (wav == null) return;
    final gen = ++_opGeneration;
    await _playWav(wav, gen);
  }

  Future<void> _playWav(Uint8List wav, int gen) async {
    _stopTick();
    _phaseStartMs = _nowMs();
    _emit(
      MicTestState(
        phase: MicTestPhase.playing,
        elapsedMs: 0,
        recordedMs: _recordedDurationMs,
        maxDurationMs: maxDurationMs,
        hasRecording: true,
      ),
    );
    await _player.stop();
    if (_disposed || gen != _opGeneration) return;

    _phaseStartMs = _nowMs();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_disposed || gen != _opGeneration || !_state.isPlaying) return;
      final elapsed = (_nowMs() - _phaseStartMs).clamp(0, _recordedDurationMs);
      _emit(_state.copyWith(elapsedMs: elapsed));
    });
    try {
      await _player.play(wav);
      if (_disposed || gen != _opGeneration) return;
      _stopTick();
      _emit(
        MicTestState(
          phase: MicTestPhase.idle,
          elapsedMs: 0,
          recordedMs: _recordedDurationMs,
          maxDurationMs: maxDurationMs,
          hasRecording: true,
        ),
      );
    } on Object catch (e) {
      if (_disposed || gen != _opGeneration) return;
      _stopTick();
      _emit(
        MicTestState(
          phase: MicTestPhase.idle,
          elapsedMs: 0,
          recordedMs: _recordedDurationMs,
          maxDurationMs: maxDurationMs,
          hasRecording: true,
          error: e.toString(),
        ),
      );
    }
  }

  /// 再生を停止する（録音データは保持する）。
  Future<void> stopPlayback() async {
    if (_disposed || !_state.isPlaying) return;
    final gen = ++_opGeneration;
    _stopTick();
    await _player.stop();
    if (_disposed || gen != _opGeneration) return;
    _emit(
      MicTestState(
        phase: MicTestPhase.idle,
        elapsedMs: 0,
        recordedMs: _recordedDurationMs,
        maxDurationMs: maxDurationMs,
        hasRecording: _recordedWav != null,
      ),
    );
  }

  /// 録音・再生をすべて止め、録音データも破棄する（設定画面を閉じたとき）。
  Future<void> reset() async {
    if (_disposed) return;
    final gen = ++_opGeneration;
    _stopTick();
    _pcmBuffer.clear();
    _recordedWav = null;
    _recordedDurationMs = 0;
    await _player.stop();
    if (_disposed || gen != _opGeneration) return;
    _emit(MicTestState(maxDurationMs: maxDurationMs));
  }

  void _stopTick() {
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _opGeneration++;
    _stopTick();
    _pcmBuffer.clear();
    _recordedWav = null;
    await _player.dispose();
    await _controller.close();
  }
}
