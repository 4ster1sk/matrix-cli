// WHIP パススルー配信の配信側 (LiveKit 送信) 検査。
// ignore_for_file: prefer_initializing_formals
//
// 共有開始後に配信側ピア接続の統計を読み、サーバーがコーデックを
// 書き換えていないか・パススルーエンコーダーが使われているかを検査する。

import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../../core/logging.dart';
import 'whip_models.dart';
import 'whip_send_stats.dart';

/// WHIP 共有中の配信側検査と統計キャッシュを管理する。
class WhipPublishMonitor {
  WhipPublishMonitor({
    required lk.Room? Function() room,
    required int Function() generation,
    required bool Function() isSharing,
    required WhipVideoCodec? Function() codec,
    required String? Function() trackCodec,
    required Future<void> Function() stopShare,
  }) : _room = room,
       _generation = generation,
       _isSharing = isSharing,
       _codec = codec,
       _trackCodec = trackCodec,
       _stopShare = stopShare;

  final lk.Room? Function() _room;
  final int Function() _generation;
  final bool Function() _isSharing;
  final WhipVideoCodec? Function() _codec;
  final String? Function() _trackCodec;
  final Future<void> Function() _stopShare;

  /// 配信側検査を走らせる間隔（共有開始からの経過時間）。
  static const List<Duration> _checkDelays = [
    Duration(seconds: 2),
    Duration(seconds: 6),
  ];

  Timer? _checkTimer;
  int _checkRound = 0;
  WhipSendStats? _sendStats;
  String? _lastSendStatsNote;

  /// 共有開始ごとに進めるトークン。古い in-flight 検査の結果を無効化する。
  int _shareToken = 0;

  bool _isCurrent(int generation, int token) =>
      token == _shareToken &&
      generation == _generation() &&
      _isSharing() &&
      _codec() != null;

  /// 共有中の WHIP 配信の、配信側統計の最新スナップショット。
  WhipSendStats? get stats => _codec() == null ? null : _sendStats;

  /// 共有中の WHIP 配信の統計を現在値へ更新する。
  ///
  /// 設定画面の統計カードが定期的に呼ぶ。統計が取れないときは直近の
  /// スナップショットを返して、共有の制御やログには影響させない。
  Future<WhipSendStats?> refresh() async {
    if (_codec() == null || !_isSharing()) return null;
    final token = _shareToken;
    String note;
    try {
      // `engine` / `publisher` は LiveKit が internal 指定しているが、配信側の
      // 統計はここ以外に読めないため意図的に参照する (読み取り専用)。
      // ignore: invalid_use_of_internal_member
      final pc = _room()?.engine.publisher?.pc;
      if (pc == null) {
        note = 'publisher PC が見つからない (ルーム再接続中?)';
      } else {
        final reports = await pc.getStats();
        if (token != _shareToken) return null;
        final sendStats = parseWhipSendStats(reports);
        if (sendStats == null) {
          note =
              '統計に映像 outbound-rtp が無い (types='
              '${reports.map((r) => r.type).toSet().join(',')})';
        } else {
          _sendStats = sendStats;
          _lastSendStatsNote = null;
          return _sendStats;
        }
      }
    } on Object catch (e) {
      note = '例外: $e';
    }
    if (token != _shareToken) return null;
    // 統計取れない状態が続くので、理由が変わったときだけログへ出す。
    if (note != _lastSendStatsNote) {
      _lastSendStatsNote = note;
      log('voice').info('WHIP 配信側統計: $note');
    }
    return _sendStats;
  }

  /// 共有開始後の配信側検査を予約する。
  void begin(int generation) {
    cancel();
    if (_codec() == null) return;
    final token = ++_shareToken;
    _checkTimer = Timer(_checkDelays.first, () {
      _checkTimer = null;
      unawaited(_check(generation, token));
    });
  }

  /// 検査と統計キャッシュを破棄する。
  void cancel() {
    _shareToken++;
    _checkTimer?.cancel();
    _checkTimer = null;
    _checkRound = 0;
    _sendStats = null;
    _lastSendStatsNote = null;
  }

  /// WHIP 共有の配信側（LiveKit 送信）を検査し、問題があればログへ残す。
  ///
  /// サーバーが配信コーデックを書き換えていた場合はパススルーが壊れている
  /// ので共有を停止する。コーデック一致でもエンコーダーがパススルーでは
  /// ない・フレームが 1 も送れていない場合は警告だけ出す。
  Future<void> _check(int generation, int token) async {
    if (!_isCurrent(generation, token)) return;
    final codec = _codec()!;
    final round = _checkRound;
    WhipSendStats? sendStats;
    try {
      // `engine` / `publisher` は LiveKit が internal 指定しているが、配信側の
      // 統計はここ以外に読めないため意図的に参照する (読み取り専用)。
      // ignore: invalid_use_of_internal_member
      final engine = _room()?.engine;
      // ignore: invalid_use_of_internal_member
      final pc = engine?.publisher?.pc;
      if (pc != null) {
        final reports = await pc.getStats();
        if (!_isCurrent(generation, token)) return;
        sendStats = parseWhipSendStats(reports);
        if (round == 0) {
          final offer = await pc.getLocalDescription();
          if (!_isCurrent(generation, token)) return;
          final answer = await pc.getRemoteDescription();
          if (!_isCurrent(generation, token)) return;
          final enabled = engine!.enabledPublishCodecs
              ?.map((c) => c.mime.toLowerCase())
              .where((m) => m.startsWith('video/'))
              .toList();
          log('voice').info(
            'WHIP 配信側の SDP: '
            'offer=${videoCodecsInSdp(offer?.sdp)}, '
            'answer=${videoCodecsInSdp(answer?.sdp)}, '
            'enabledPublishCodecs=$enabled',
          );
          try {
            final recvCaps = await rtc.getRtpReceiverCapabilities('video');
            if (!_isCurrent(generation, token)) return;
            final sendCaps = await rtc.getRtpSenderCapabilities('video');
            if (!_isCurrent(generation, token)) return;
            String describe(rtc.RTCRtpCapabilities caps) {
              final codecs = caps.codecs;
              if (codecs == null) return '';
              return codecs
                  .map((c) => c.mimeType.toLowerCase())
                  .where((m) => m.startsWith('video/'))
                  .join(',');
            }

            log('voice').info(
              'WHIP 配信側の映像コーデック能力: '
              'receiver=${describe(recvCaps)}, '
              'sender=${describe(sendCaps)}',
            );
          } on Object catch (e) {
            log('voice').fine('WHIP の映像コーデック能力取得に失敗しました', e);
          }
        }
      }
    } on Object catch (e) {
      log('voice').fine('WHIP の配信側統計の取得に失敗しました', e);
    }
    if (!_isCurrent(generation, token)) return;
    _checkRound = round + 1;
    _sendStats = sendStats;
    final trackCodec = _trackCodec();
    final statsCodec = sendStats?.codecName;
    final actualCodec = (statsCodec != null && statsCodec.isNotEmpty)
        ? statsCodec
        : (trackCodec ?? 'unknown');
    log('voice').info(
      'WHIP 配信側 (${_checkDelays[round].inSeconds}s): '
      'codec=$actualCodec, requested=${codec.name}, '
      'trackCodec=${trackCodec ?? '-'}, '
      'encoder=${sendStats?.encoderImplementation ?? 'unknown'}, '
      'framesSent=${sendStats?.framesSent ?? -1}, '
      'fps=${sendStats?.framesPerSecond ?? -1}',
    );
    final mismatch = whipCodecMismatch(
      trackCodec: trackCodec,
      statsCodecName: statsCodec,
      requested: codec,
    );
    if (mismatch != null) {
      if (!_isCurrent(generation, token)) return;
      log('voice').warning(
        'WHIP の配信コーデックがサーバー側で書き換えられました '
        '(要求: ${codec.name}, 実際: $mismatch)。'
        'パススルーは映像を送れないため共有を停止します',
      );
      await _stopShare();
      return;
    }
    final encoder = sendStats?.encoderImplementation;
    if (encoder != null && !encoder.startsWith('Passthrough')) {
      log('voice').warning(
        'WHIP の配信エンコーダーがパススルーではありません '
        '(encoder: $encoder)',
      );
    }
    // 最終ラウンドで 1 フレームも送れていなければ、エンコーダーが
    // リレーされたフレームを全て拒否している（コーデック不一致と同様の症状）。
    if (_checkRound == _checkDelays.length &&
        sendStats != null &&
        sendStats.framesSent == 0) {
      log('voice').warning(
        'WHIP は LiveKit へ映像フレームを 1 も送れていません '
        '(エンコーダーがフレームを拒否している可能性)',
      );
    }
    if (_checkRound < _checkDelays.length && _isCurrent(generation, token)) {
      _checkTimer = Timer(_checkDelays[_checkRound] - _checkDelays[round], () {
        _checkTimer = null;
        unawaited(_check(generation, token));
      });
    }
  }
}
