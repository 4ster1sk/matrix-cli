// LiveKit のトラック購読制御と視聴・拡大状態の管理。

import 'dart:async';

import 'package:livekit_client/livekit_client.dart' as lk;

import '../../../core/logging.dart';
import '../voice_models.dart';
import 'voice_identity.dart';

// コンストラクタの引数名を読みやすい公開名に保つため、private フィールドへの
// 代入には initializing formal を使わない。
// ignore_for_file: prefer_initializing_formals

/// 参加者マイク音声トラックを購読すべきかを返す。
bool shouldSubscribeParticipantAudio({required bool deafened}) => !deafened;

/// 指定の配信映像トラックを購読すべきかを返す。
bool shouldSubscribeStreamVideo({
  required String streamId,
  required Set<String> watchedStreamIds,
}) => watchedStreamIds.contains(streamId);

/// 指定の配信音声トラック（`screenShareAudio`）を購読すべきかを返す。
bool shouldSubscribeStreamAudio({
  required String streamId,
  required Set<String> watchedStreamIds,
  required bool deafened,
  required bool muted,
}) => !deafened && !muted && watchedStreamIds.contains(streamId);

/// LiveKit のトラック購読と視聴中・拡大表示中の配信状態を管理する。
///
/// `VoiceController` の通話状態・ルーム・設定はコールバック経由で毎回参照し、
/// キャッシュしない。
class VoiceTrackSubscriptionController {
  VoiceTrackSubscriptionController({
    required Iterable<lk.Room> Function() allRooms,
    required String Function(String identity) keyForIdentity,
    required bool Function() isDeafened,
    required bool Function(String streamId) isStreamAudioMuted,
  }) : _allRooms = allRooms,
       _keyForIdentity = keyForIdentity,
       _isDeafened = isDeafened,
       _isStreamAudioMuted = isStreamAudioMuted;

  final Iterable<lk.Room> Function() _allRooms;
  final String Function(String identity) _keyForIdentity;
  final bool Function() _isDeafened;
  final bool Function(String streamId) _isStreamAudioMuted;

  /// `subscribe()` 送信済みで `TrackSubscribedEvent` 待ちのトラック SID。
  final Set<String> _pendingSubscribeSids = {};

  /// 視聴中の映像トラック（リモート配信とローカルカメラ・ローカル画面共有）。
  final Set<String> _watchedStreamIds = {};
  String? _focusedStreamId;

  Set<String> get watchedStreamIds => _watchedStreamIds;

  String? get focusedStreamId => _focusedStreamId;

  void setFocusedId(String? streamId) {
    _focusedStreamId = streamId;
  }

  void forgetPendingSid(String sid) {
    _pendingSubscribeSids.remove(sid);
  }

  void clearPendingForRoom(lk.Room? room) {
    if (room == null) return;
    for (final p in room.remoteParticipants.values) {
      for (final pub in p.trackPublications.values) {
        _pendingSubscribeSids.remove(pub.sid);
      }
    }
  }

  void clearPendingIds() {
    _pendingSubscribeSids.clear();
  }

  /// スピーカーミュート中は音声トラックを購読せず、配信映像・配信音声は視聴中のものだけ購読する。
  void syncAll() {
    for (final r in _allRooms()) {
      if (r.connectionState != lk.ConnectionState.connected) continue;
      for (final p in r.remoteParticipants.values) {
        syncParticipant(r, p);
      }
    }
  }

  void syncParticipant(lk.Room? room, lk.RemoteParticipant p) {
    if (room == null || room.connectionState != lk.ConnectionState.connected) {
      return;
    }
    for (final pub in p.videoTrackPublications) {
      syncPublication(room, p, pub);
    }
    for (final pub in p.audioTrackPublications) {
      syncPublication(room, p, pub);
    }
  }

  void syncPublication(
    lk.Room? room,
    lk.RemoteParticipant p,
    lk.RemoteTrackPublication pub,
  ) {
    if (room == null || room.connectionState != lk.ConnectionState.connected) {
      return;
    }
    final key = _keyForIdentity(p.identity);
    final bool want;
    if (pub.kind == lk.TrackType.VIDEO) {
      final source = switch (pub.source) {
        lk.TrackSource.screenShareVideo => VoiceVideoSource.screenShare,
        lk.TrackSource.camera => VoiceVideoSource.camera,
        _ => null,
      };
      if (source == null) return;
      final streamId = '$key|${source.name}';
      want = shouldSubscribeStreamVideo(
        streamId: streamId,
        watchedStreamIds: _watchedStreamIds,
      );
    } else if (pub.kind == lk.TrackType.AUDIO) {
      if (pub.source == lk.TrackSource.screenShareAudio) {
        final streamId = '$key|${VoiceVideoSource.screenShare.name}';
        want = shouldSubscribeStreamAudio(
          streamId: streamId,
          watchedStreamIds: _watchedStreamIds,
          deafened: _isDeafened(),
          muted: _isStreamAudioMuted(streamId),
        );
      } else {
        // スピーカーミュート中は参加者マイク音声も購読しない。
        want = shouldSubscribeParticipantAudio(deafened: _isDeafened());
      }
    } else {
      return;
    }

    if (want) {
      if (!pub.subscribed &&
          pub.subscriptionAllowed &&
          _pendingSubscribeSids.add(pub.sid)) {
        unawaited(_subscribePublication(pub));
      }
    } else {
      _pendingSubscribeSids.remove(pub.sid);
      if (pub.subscribed) {
        unawaited(_unsubscribePublication(pub));
      }
    }
  }

  Future<void> _subscribePublication(lk.RemoteTrackPublication pub) async {
    try {
      await pub.subscribe();
    } on Object catch (e) {
      _pendingSubscribeSids.remove(pub.sid);
      log('voice').fine('トラック購読要求をスキップ (sid=${pub.sid}): $e');
    }
  }

  Future<void> _unsubscribePublication(lk.RemoteTrackPublication pub) async {
    try {
      await pub.unsubscribe();
    } on Object catch (e) {
      log('voice').fine('トラック購読解除をスキップ (sid=${pub.sid}): $e');
    }
  }

  void addLocalWatch(String streamId) {
    _watchedStreamIds.add(streamId);
  }

  void removeLocalWatch(String streamId) {
    _watchedStreamIds.remove(streamId);
    if (_focusedStreamId == streamId) _focusedStreamId = null;
  }

  void clearWatchedAndFocus() {
    _watchedStreamIds.clear();
    _focusedStreamId = null;
  }

  /// メンバーシップ遅延到着でハッシュ化 ID が解決されたときに、
  /// 視聴中・拡大表示中の配信 ID を正規キーへ移行する。
  void migrateWatchedIds(Map<String, String> identityMap) {
    if (_watchedStreamIds.isNotEmpty) {
      final migrated = {
        for (final id in _watchedStreamIds) migrateStreamId(id, identityMap),
      };
      _watchedStreamIds
        ..clear()
        ..addAll(migrated);
    }
    if (_focusedStreamId != null) {
      _focusedStreamId = migrateStreamId(_focusedStreamId!, identityMap);
    }
  }

  /// 視聴中・拡大表示中の状態を現在存在する配信だけに絞る。
  /// 何か変わったら true を返す。
  bool pruneToActive(Set<String> activeStreamIds) {
    var changed = false;
    final before = _watchedStreamIds.length;
    _watchedStreamIds.removeWhere((id) => !activeStreamIds.contains(id));
    if (_watchedStreamIds.length != before) changed = true;
    if (_focusedStreamId != null &&
        (!activeStreamIds.contains(_focusedStreamId) ||
            !_watchedStreamIds.contains(_focusedStreamId))) {
      _focusedStreamId = null;
      changed = true;
    }
    return changed;
  }
}
