// 参加者一覧・映像配信一覧の再構築と視聴・拡大状態の同期。

import 'dart:async';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';

import '../../../core/logging.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../rtc/call_membership.dart';
import '../voice_models.dart';
import 'voice_audio_preferences.dart';
import 'voice_camera_controller.dart';
import 'voice_identity.dart' as voice_identity;
import 'voice_mic_meter_controller.dart';
import 'voice_participant_builder.dart';
import 'voice_screen_share_controller.dart';
import 'voice_sound_effect_controller.dart';
import 'voice_track_subscriptions.dart';

// コンストラクタの引数名を読みやすい公開名に保つため、private フィールドへの
// 代入には initializing formal を使わない。
// ignore_for_file: prefer_initializing_formals

/// 参加者一覧・映像配信一覧の構築結果と視聴状態を `VoiceController` の
/// 状態へ同期する。
///
/// 通話状態・ルーム・設定はコールバック経由で毎回参照し、キャッシュしない。
class VoiceParticipantSyncController {
  VoiceParticipantSyncController({
    required VoiceParticipantBuilder builder,
    required VoiceTrackSubscriptionController subscriptions,
    required VoiceCameraController camera,
    required VoiceScreenShareController screenShare,
    required VoiceAudioPreferences audioPreferences,
    required VoiceMicMeterController micMeter,
    required String deafenedAttribute,
    required int Function() generation,
    required AppLocalizations Function() l10n,
    required Future<void> Function(String message) failCall,
    required Future<void> Function() publishDeafenedAttribute,
    required Future<void> Function(
      String identity,
      lk.RemoteAudioTrack track, {
      required lk.TrackSource source,
    })
    applyRemoteAudio,
    required Room? Function() room,
    required lk.Room? Function() primaryLkRoom,
    required Iterable<lk.Room> Function() lkRooms,
    required List<RtcCallMembership> Function() memberships,
    required List<RtcCallMembership> Function(Room room) membershipsForRoom,
    required String? Function() ownUserId,
    required String? Function() ownDeviceId,
    required VoiceCallState Function() state,
    required void Function(VoiceCallState) emit,
    required bool Function() isSelfMuted,
    required bool Function() isDeafened,
    required double Function() vadThresholdDb,
    required String? Function() localCameraStreamId,
    required String? Function() localScreenShareStreamId,
    required bool Function(String userId) effectiveNoiseSuppression,
    required void Function(Map<String, String> identityMap)
    migrateStreamAudioKeys,
    required void Function() syncTrackSubscriptions,
    required VoiceSoundEffectController soundEffects,
    required void Function(String roomId) notifyRoomChanged,
  }) : _builder = builder,
       _subscriptions = subscriptions,
       _camera = camera,
       _screenShare = screenShare,
       _audioPreferences = audioPreferences,
       _micMeter = micMeter,
       _deafenedAttribute = deafenedAttribute,
       _generation = generation,
       _l10n = l10n,
       _failCall = failCall,
       _publishDeafenedAttribute = publishDeafenedAttribute,
       _applyRemoteAudio = applyRemoteAudio,
       _room = room,
       _primaryLkRoom = primaryLkRoom,
       _lkRooms = lkRooms,
       _memberships = memberships,
       _membershipsForRoom = membershipsForRoom,
       _ownUserId = ownUserId,
       _ownDeviceId = ownDeviceId,
       _state = state,
       _emit = emit,
       _isSelfMuted = isSelfMuted,
       _isDeafened = isDeafened,
       _vadThresholdDb = vadThresholdDb,
       _localCameraStreamId = localCameraStreamId,
       _localScreenShareStreamId = localScreenShareStreamId,
       _effectiveNoiseSuppression = effectiveNoiseSuppression,
       _migrateStreamAudioKeys = migrateStreamAudioKeys,
       _syncTrackSubscriptions = syncTrackSubscriptions,
       _soundEffects = soundEffects,
       _notifyRoomChanged = notifyRoomChanged;

  final VoiceParticipantBuilder _builder;
  final VoiceTrackSubscriptionController _subscriptions;
  final VoiceCameraController _camera;
  final VoiceScreenShareController _screenShare;
  final VoiceAudioPreferences _audioPreferences;
  final VoiceMicMeterController _micMeter;
  final String _deafenedAttribute;
  final int Function() _generation;
  final AppLocalizations Function() _l10n;
  final Future<void> Function(String message) _failCall;
  final Future<void> Function() _publishDeafenedAttribute;
  final Future<void> Function(
    String identity,
    lk.RemoteAudioTrack track, {
    required lk.TrackSource source,
  })
  _applyRemoteAudio;
  final Room? Function() _room;
  final lk.Room? Function() _primaryLkRoom;
  final Iterable<lk.Room> Function() _lkRooms;
  final List<RtcCallMembership> Function() _memberships;
  final List<RtcCallMembership> Function(Room room) _membershipsForRoom;
  final String? Function() _ownUserId;
  final String? Function() _ownDeviceId;
  final VoiceCallState Function() _state;
  final void Function(VoiceCallState) _emit;
  final bool Function() _isSelfMuted;
  final bool Function() _isDeafened;
  final double Function() _vadThresholdDb;
  final String? Function() _localCameraStreamId;
  final String? Function() _localScreenShareStreamId;
  final bool Function(String userId) _effectiveNoiseSuppression;
  final void Function(Map<String, String> identityMap) _migrateStreamAudioKeys;
  final void Function() _syncTrackSubscriptions;
  final void Function(String roomId) _notifyRoomChanged;
  final VoiceSoundEffectController _soundEffects;

  /// 再接続完了後の再構築で、配信をベースラインとして静かに登録するか。
  bool _resetSoundBaselineOnRebuild = false;

  /// 視聴中の映像トラック（リモート配信とローカルカメラ・ローカル画面共有）。
  final Map<String, lk.VideoTrack> _videoTracks = {};

  void rebuild() {
    final room = _room();
    final state = _state();
    if (room == null || !state.isActive) return;
    final prevWatched = Set<String>.of(_subscriptions.watchedStreamIds);
    final prevFocused = _subscriptions.focusedStreamId;
    final memberships = _memberships();
    final identityMap = voice_identity.buildIdentityKeyMap(memberships);
    // メンバーシップ遅延到着でハッシュ化 ID が解決された場合、配信ミュート・音量・視聴・選択状態を引き継ぐ。
    if (identityMap.isNotEmpty) {
      _migrateStreamAudioKeys(identityMap);
      _subscriptions.migrateWatchedIds(identityMap);
      _soundEffects.migrateStreamIds(identityMap);
    }
    final cameraTrack = _camera.track;
    final screenShareTrack = _screenShare.track;
    final output = _builder.build(
      VoiceParticipantBuildInput(
        room: room,
        lkRooms: _lkRooms(),
        primaryLkRoom: _primaryLkRoom(),
        memberships: memberships,
        ownUserId: _ownUserId(),
        ownDeviceId: _ownDeviceId(),
        selfMuted: _isSelfMuted(),
        deafened: _isDeafened(),
        transmitting: state.transmitting,
        lastLevelDb: _micMeter.lastLevelDb,
        vadThresholdDb: _vadThresholdDb(),
        cameraFacing: _camera.facing,
        localCameraTrack: cameraTrack,
        localCameraPublicationSid: cameraTrack == null
            ? null
            : _camera.publicationSidFor(cameraTrack),
        localCameraStreamId: _localCameraStreamId(),
        localScreenShareTrack: screenShareTrack,
        localScreenSharePublicationSid: screenShareTrack == null
            ? null
            : _screenShare.publicationSidFor(screenShareTrack),
        localScreenShareStreamId: _localScreenShareStreamId(),
        participantVolume: (key) => _audioPreferences.participantVolume(key),
        effectiveNoiseSuppression: _effectiveNoiseSuppression,
        isStreamAudioMuted: (streamId) =>
            _audioPreferences.isStreamAudioMuted(streamId),
        streamAudioVolumeOrDefault: (streamId) =>
            _audioPreferences.streamAudioVolume(streamId) ??
            kDefaultParticipantVolume,
        deafenedAttributeValue: _deafenedAttribute,
      ),
    );
    _videoTracks
      ..clear()
      ..addAll(output.videoTracks);
    final out = output.participants;
    final streams = output.videoStreams;
    _subscriptions.pruneToActive(output.activeStreamIds);
    if (!voiceSetEquals(_subscriptions.watchedStreamIds, prevWatched) ||
        _subscriptions.focusedStreamId != prevFocused) {
      _syncTrackSubscriptions();
    }

    final participantsUnchanged = voiceListEquals(out, state.participants);
    final streamsUnchanged = voiceListEquals(streams, state.videoStreams);
    final watchedUnchanged = voiceSetEquals(
      _subscriptions.watchedStreamIds,
      state.watchedStreamIds,
    );
    final focusUnchanged =
        _subscriptions.focusedStreamId == state.focusedStreamId;
    final cameraEnabled = _camera.isActive;
    final cameraBusy = _camera.busy;
    final cameraFacing = _camera.facing;
    final screenShareEnabled = _screenShare.isSharing;
    final screenShareBusy = _screenShare.busy;
    final screenShareSourceName = _screenShare.sourceName;
    // カメラと画面共有の配信状態（busy・有効・共有元名）が変わったか。
    final broadcastUnchanged =
        cameraEnabled == state.cameraEnabled &&
        cameraBusy == state.cameraBusy &&
        cameraFacing == state.cameraFacing &&
        screenShareEnabled == state.screenShareEnabled &&
        screenShareBusy == state.screenShareBusy &&
        screenShareSourceName == state.screenShareSourceName;
    if (!(participantsUnchanged &&
        streamsUnchanged &&
        watchedUnchanged &&
        focusUnchanged &&
        broadcastUnchanged)) {
      _emit(
        state.copyWith(
          participants: List.unmodifiable(out),
          videoStreams: List.unmodifiable(streams),
          watchedStreamIds: Set.unmodifiable(_subscriptions.watchedStreamIds),
          focusedStreamId: _subscriptions.focusedStreamId,
          cameraEnabled: cameraEnabled,
          cameraBusy: cameraBusy,
          cameraFacing: cameraFacing,
          screenShareEnabled: screenShareEnabled,
          screenShareBusy: screenShareBusy,
          screenShareSourceName: screenShareSourceName,
        ),
      );
      if (!participantsUnchanged) {
        _notifyRoomChanged(room.id);
      }
    }
    final streamIds = [for (final s in streams) s.streamId];
    final resetSoundBaseline = _resetSoundBaselineOnRebuild;
    _resetSoundBaselineOnRebuild = false;
    if (resetSoundBaseline) {
      _soundEffects.onReconnected(streamIds: streamIds);
    } else {
      _soundEffects.updateStreams(streamIds, status: state.status);
    }
  }

  /// LiveKit のイベントに応じて接続状態・購読状態・参加者一覧を同期する。
  void handleLivekitEvent(int gen, lk.RoomEvent event) {
    if (gen != _generation()) return;
    switch (event) {
      case lk.RoomReconnectingEvent():
      case lk.RoomAttemptReconnectEvent():
        if (_state().status == VoiceConnectionStatus.connected) {
          _emit(_state().copyWith(status: VoiceConnectionStatus.reconnecting));
        }
      case lk.RoomReconnectedEvent():
        if (_state().status == VoiceConnectionStatus.reconnecting) {
          _emit(_state().copyWith(status: VoiceConnectionStatus.connected));
          _resetSoundBaselineOnRebuild = true;
        }
        unawaited(_publishDeafenedAttribute());
        _subscriptions.clearPendingForRoom(_primaryLkRoom());
        _subscriptions.syncAll();
      case lk.RoomDisconnectedEvent(:final reason):
        if (reason != lk.DisconnectReason.clientInitiated &&
            _state().isActive) {
          unawaited(
            _failCall(_l10n().voiceErrorSfuDisconnected('${reason?.name}')),
          );
          return;
        }
      case lk.ParticipantConnectedEvent(:final participant):
        _subscriptions.syncParticipant(_primaryLkRoom(), participant);
      case lk.TrackPublishedEvent(:final participant, :final publication):
        _subscriptions.syncPublication(
          _primaryLkRoom(),
          participant,
          publication,
        );
      case lk.TrackUnpublishedEvent(:final publication):
      case lk.TrackUnsubscribedEvent(:final publication):
        _subscriptions.forgetPendingSid(publication.sid);
      case lk.TrackSubscribedEvent(
        :final participant,
        :final publication,
        :final track,
      ):
        _subscriptions.forgetPendingSid(publication.sid);
        if (track is lk.RemoteAudioTrack) {
          log('voice').info(
            'プライマリ SFU の音声トラックを購読: '
            'identity=${participant.identity} source=${publication.source.name}',
          );
          unawaited(
            _applyRemoteAudio(
              participant.identity,
              track,
              source: publication.source,
            ),
          );
        } else if (track is lk.RemoteVideoTrack) {
          log('voice').info(
            'プライマリ SFU の映像トラックを購読: '
            'identity=${participant.identity} source=${publication.source.name}',
          );
        }
        _subscriptions.syncPublication(
          _primaryLkRoom(),
          participant,
          publication,
        );
      case lk.TrackE2EEStateEvent(:final participant, :final state):
        if (state != lk.E2EEState.kOk && state != lk.E2EEState.kNew) {
          log('voice').warning(
            'プライマリ SFU E2EE 状態: identity=${participant.identity} state=${state.name}',
          );
        }
      default:
        break;
    }
    rebuild();
  }

  /// サイドバー用: [room] の通話参加者。
  ///
  /// 自分が参加中のルームなら LiveKit の情報で補完した一覧、それ以外はルーム状態の
  /// メンバーシップから作った一覧（発話中などは分からない）を返す。
  List<VoiceParticipant> roomParticipants(Room room) {
    final state = _state();
    if (state.isActive && state.roomId == room.id) {
      return state.participants;
    }
    return _builder.buildRoomParticipants(
      room: room,
      memberships: _membershipsForRoom(room),
      ownUserId: _ownUserId(),
      ownDeviceId: _ownDeviceId(),
      participantVolume: (key) => _audioPreferences.participantVolume(key),
      effectiveNoiseSuppression: _effectiveNoiseSuppression,
    );
  }

  /// 指定した配信の視聴（購読）を開始する（拡大表示には切り替えない）。
  void watchStream(String streamId) {
    if (!_state().videoStreams.any((s) => s.streamId == streamId)) return;
    if (_subscriptions.watchedStreamIds.contains(streamId)) return;
    _subscriptions.addLocalWatch(streamId);
    _emit(
      _state().copyWith(
        watchedStreamIds: Set.unmodifiable(_subscriptions.watchedStreamIds),
      ),
    );
    _subscriptions.syncAll();
  }

  /// 指定した配信の視聴（購読）を終了する。拡大表示中だった場合は解除する。
  void unwatchStream(String streamId) {
    final removed = _subscriptions.watchedStreamIds.contains(streamId);
    final clearedFocus = _subscriptions.focusedStreamId == streamId;
    if (!removed && !clearedFocus) return;
    _subscriptions.removeLocalWatch(streamId);
    final state = _state();
    _emit(
      state.copyWith(
        watchedStreamIds: Set.unmodifiable(_subscriptions.watchedStreamIds),
        focusedStreamId: clearedFocus ? null : state.focusedStreamId,
      ),
    );
    _subscriptions.syncAll();
  }

  /// メインステージに拡大表示する配信を選択する（null で小画面モードへ戻す）。
  ///
  /// 未視聴の配信を指定した場合は自動的に視聴（購読）も開始する。
  /// null を指定した場合は拡大表示のみ解除し、視聴（購読）は継続する。
  void setFocusedStream(String? streamId) {
    if (streamId != null &&
        !_state().videoStreams.any((s) => s.streamId == streamId)) {
      return;
    }
    final addedWatch =
        streamId != null && !_subscriptions.watchedStreamIds.contains(streamId);
    if (_subscriptions.focusedStreamId == streamId && !addedWatch) return;
    if (addedWatch) _subscriptions.addLocalWatch(streamId);
    _subscriptions.setFocusedId(streamId);
    final state = _state();
    _emit(
      state.copyWith(
        watchedStreamIds: addedWatch
            ? Set.unmodifiable(_subscriptions.watchedStreamIds)
            : state.watchedStreamIds,
        focusedStreamId: streamId,
      ),
    );
    if (addedWatch) _subscriptions.syncAll();
  }

  /// 配信 ID に対応する映像トラックを返す（UI の VideoTrackRenderer 用）。
  lk.VideoTrack? videoTrackFor(String streamId) => _videoTracks[streamId];

  void clearVideoTracks() => _videoTracks.clear();
}
