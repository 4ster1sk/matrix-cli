// mic_test_recorder.dart のテスト。

import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/features/voice/mic_test_recorder.dart';

class _FakePlayer implements MicTestAudioPlayer {
  final List<Uint8List> played = [];
  Completer<void>? _current;
  Completer<void>? stopBlocker;
  Object? errorToThrow;
  int stopCount = 0;
  bool disposed = false;

  @override
  Future<void> play(Uint8List wavBytes) async {
    played.add(wavBytes);
    if (errorToThrow != null) throw errorToThrow!;
    final c = Completer<void>();
    _current = c;
    await c.future;
  }

  void completePlayback() {
    final c = _current;
    _current = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  @override
  Future<void> stop() async {
    stopCount++;
    final blocker = stopBlocker;
    if (blocker != null && !blocker.isCompleted) {
      await blocker.future;
    }
    completePlayback();
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await stop();
  }
}

void main() {
  group('WAV エンコード・変換', () {
    test('encodeWavPcm16 が正しい RIFF/WAVE ヘッダを生成する（16kHz mono）', () {
      final pcm = Uint8List.fromList([0x01, 0x02, 0x03, 0x04]);
      final wav = encodeWavPcm16(pcm, sampleRate: 16000, channels: 1);
      expect(wav.length, 48);
      final bd = ByteData.sublistView(wav);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(bd.getUint32(4, Endian.little), 40);
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(wav.sublist(12, 16)), 'fmt ');
      expect(bd.getUint32(16, Endian.little), 16);
      expect(bd.getUint16(20, Endian.little), 1); // PCM
      expect(bd.getUint16(22, Endian.little), 1); // mono
      expect(bd.getUint32(24, Endian.little), 16000); // sampleRate
      expect(bd.getUint32(28, Endian.little), 32000); // byteRate
      expect(bd.getUint16(32, Endian.little), 2); // blockAlign
      expect(bd.getUint16(34, Endian.little), 16); // bitsPerSample
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
      expect(bd.getUint32(40, Endian.little), 4);
      expect(wav.sublist(44), pcm);
    });

    test('encodeWavPcm16 は 48kHz stereo で blockAlign 端数を切り捨てる', () {
      final pcm = Uint8List.fromList([1, 2, 3, 4, 5, 6]); // 4 の倍数に揃えて 4B
      final wav = encodeWavPcm16(pcm, sampleRate: 48000, channels: 2);
      expect(wav.length, 48);
      final bd = ByteData.sublistView(wav);
      expect(bd.getUint16(22, Endian.little), 2); // stereo
      expect(bd.getUint32(24, Endian.little), 48000); // sampleRate
      expect(bd.getUint32(28, Endian.little), 192000); // byteRate
      expect(bd.getUint16(32, Endian.little), 4); // blockAlign
      expect(bd.getUint32(40, Endian.little), 4);
      expect(wav.sublist(44), [1, 2, 3, 4]);
    });

    test('float32ToPcm16 が NaN・クランプ・端数バイトを安全に処理する', () {
      final f32 = ByteData(5 * 4)
        ..setFloat32(0, 0.0, Endian.little)
        ..setFloat32(4, 1.5, Endian.little)
        ..setFloat32(8, -1.5, Endian.little)
        ..setFloat32(12, double.nan, Endian.little)
        ..setFloat32(16, -1.0, Endian.little);
      final out = float32ToPcm16(f32.buffer.asUint8List());
      final bd = ByteData.sublistView(out);
      expect(bd.getInt16(0, Endian.little), 0);
      expect(bd.getInt16(2, Endian.little), 32767);
      expect(bd.getInt16(4, Endian.little), -32767);
      expect(bd.getInt16(6, Endian.little), 0);
      expect(bd.getInt16(8, Endian.little), -32767);
      expect(float32ToPcm16(Uint8List(3)), isEmpty);
    });
  });

  group('MicTestRecorder', () {
    late _FakePlayer player;
    late int now;
    late MicTestRecorder recorder;

    setUp(() {
      player = _FakePlayer();
      now = 1000;
      recorder = MicTestRecorder(
        player: player,
        maxDurationMs: 10000,
        nowMs: () => now,
      );
    });

    tearDown(() async {
      await recorder.dispose();
    });

    test('録音 → 停止して再生 → 再生完了 → もう一度再生', () async {
      await recorder.startRecording();
      expect(recorder.state.phase, MicTestPhase.recording);

      // 16kHz mono 16bit の 1 秒分 = 32000 バイト
      recorder.addPcm16Frame(Uint8List(32000), sampleRate: 16000, channels: 1);

      final playFuture = recorder.stopRecordingAndPlay();
      await Future<void>.delayed(Duration.zero);
      expect(recorder.state.phase, MicTestPhase.playing);
      expect(recorder.state.recordedMs, 1000);
      expect(recorder.state.hasRecording, isTrue);
      expect(player.played.length, 1);
      expect(player.played.first.length, 44 + 32000);

      player.completePlayback();
      await playFuture;
      expect(recorder.state.phase, MicTestPhase.idle);
      expect(recorder.state.hasRecording, isTrue);

      // もう一度再生
      final replayFuture = recorder.replay();
      await Future<void>.delayed(Duration.zero);
      expect(recorder.state.phase, MicTestPhase.playing);
      expect(player.played.length, 2);

      await recorder.stopPlayback();
      await replayFuture;
      expect(recorder.state.phase, MicTestPhase.idle);
      expect(recorder.state.hasRecording, isTrue);
    });

    test('48kHz stereo で正しい WAV ヘッダ・長さが計算され、途中の異フォーマットは無視される', () async {
      await recorder.startRecording();
      // 48kHz stereo 16bit の 0.5 秒分 = 96000 バイト + 端数 2 バイト
      recorder.addPcm16Frame(Uint8List(96002), sampleRate: 48000, channels: 2);
      // 途中で別フォーマットが来ても無視される
      recorder.addPcm16Frame(Uint8List(3200), sampleRate: 16000, channels: 1);

      final playFuture = recorder.stopRecordingAndPlay();
      await Future<void>.delayed(Duration.zero);
      expect(recorder.state.recordedMs, 500);
      expect(player.played.length, 1);
      expect(player.played.first.length, 44 + 96000);
      final bd = ByteData.sublistView(player.played.first);
      expect(bd.getUint32(24, Endian.little), 48000);
      expect(bd.getUint16(22, Endian.little), 2);

      player.completePlayback();
      await playFuture;
    });

    test('stopRecordingAndPlay の多重呼び出しで空バッファエラーに上書きされない', () async {
      await recorder.startRecording();
      recorder.addPcm16Frame(Uint8List(3200), sampleRate: 16000, channels: 1);

      final blocker = Completer<void>();
      player.stopBlocker = blocker;

      // 1 回目が await _player.stop() で止まっている間に 2 回目を呼ぶ
      final f1 = recorder.stopRecordingAndPlay();
      final f2 = recorder.stopRecordingAndPlay();
      blocker.complete();
      await Future<void>.delayed(Duration.zero);

      expect(recorder.state.phase, MicTestPhase.playing);
      expect(recorder.state.error, isNull);
      expect(player.played.length, 1);

      player.completePlayback();
      await Future.wait([f1, f2]);
    });

    test('最大録音時間に達したら自動で再生へ移行する', () async {
      final shortRecorder = MicTestRecorder(
        player: player,
        maxDurationMs: 1000,
        nowMs: () => now,
      );
      addTearDown(shortRecorder.dispose);

      await shortRecorder.startRecording();
      // 1 秒分を超える 40000 バイトを渡すと 32000 バイトで切り詰められて自動再生
      shortRecorder.addPcm16Frame(
        Uint8List(40000),
        sampleRate: 16000,
        channels: 1,
      );
      // 直後に追加フレームや手動停止が来ても二重再生・エラーにならない
      shortRecorder.addPcm16Frame(
        Uint8List(3200),
        sampleRate: 16000,
        channels: 1,
      );
      await shortRecorder.stopRecordingAndPlay();
      await Future<void>.delayed(Duration.zero);
      expect(shortRecorder.state.phase, MicTestPhase.playing);
      expect(shortRecorder.state.error, isNull);
      expect(player.played.length, 1);
      expect(player.played.first.length, 44 + 32000);
      player.completePlayback();
    });

    test('経過時間が maxDurationMs に達するとタイマーで自動再生へ移行する', () {
      fakeAsync((async) {
        var fakeNow = 0;
        final p = _FakePlayer();
        final r = MicTestRecorder(
          player: p,
          maxDurationMs: 1000,
          nowMs: () => fakeNow,
        );
        unawaited(r.startRecording());
        async.flushMicrotasks();
        r.addPcm16Frame(Uint8List(3200), sampleRate: 16000, channels: 1);

        fakeNow = 1000;
        async.elapse(const Duration(milliseconds: 100));
        expect(r.state.phase, MicTestPhase.playing);
        expect(p.played.length, 1);

        p.completePlayback();
        unawaited(r.dispose());
        async.flushMicrotasks();
      });
    });

    test('startRecording の待機中に dispose されてもタイマーや再生が起動しない', () async {
      final blocker = Completer<void>();
      player.stopBlocker = blocker;

      final f = recorder.startRecording();
      final d = recorder.dispose();
      blocker.complete();
      await Future.wait([f, d]);

      expect(player.disposed, isTrue);
      expect(recorder.state.phase, MicTestPhase.idle);
    });

    test('音声フレームが空ならエラーになって待機へ戻る', () async {
      await recorder.startRecording();
      await recorder.stopRecordingAndPlay();
      expect(recorder.state.phase, MicTestPhase.idle);
      expect(recorder.state.hasRecording, isFalse);
      expect(recorder.state.error, isNotNull);
    });

    test('再生失敗時はエラーを記録して idle に戻る', () async {
      player.errorToThrow = StateError('player failed');
      await recorder.startRecording();
      recorder.addPcm16Frame(Uint8List(3200), sampleRate: 16000, channels: 1);
      await recorder.stopRecordingAndPlay();
      expect(recorder.state.phase, MicTestPhase.idle);
      expect(recorder.state.hasRecording, isTrue);
      expect(recorder.state.error, contains('player failed'));
    });

    test('reset で録音データが破棄される', () async {
      await recorder.startRecording();
      recorder.addPcm16Frame(Uint8List(3200), sampleRate: 16000, channels: 1);
      final playFuture = recorder.stopRecordingAndPlay();
      await Future<void>.delayed(Duration.zero);
      await recorder.reset();
      await playFuture;
      expect(recorder.state.phase, MicTestPhase.idle);
      expect(recorder.state.hasRecording, isFalse);
      expect(recorder.state.recordedMs, 0);
    });
  });
}
