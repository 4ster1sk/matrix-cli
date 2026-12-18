// 状態 B: 選択中の配信をメインステージで大きく表示し、未選択の他配信を下部に小画面表示する。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../broadcast_settings.dart';
import '../voice_models.dart';
import '../voice_providers.dart';
import 'fullscreen_video_view.dart';
import 'participant_tile.dart';
import 'video_stream_tile.dart';
import 'video_view_helpers.dart';
import 'voice_stream_feedback.dart';
import 'zoomable_video_viewport.dart';

/// 状態 B: 選択中の配信をメインステージで大きく表示し、未選択の他配信を下部に小画面表示する。
class FocusedStreamLayout extends ConsumerStatefulWidget {
  const FocusedStreamLayout({
    super.key,
    required this.roomId,
    required this.focused,
    required this.otherStreams,
    required this.watchedStreamIds,
    required this.participants,
    required this.broadcastSettings,
    required this.status,
    required this.cameraBusy,
    required this.compact,
  });

  final String roomId;
  final VoiceVideoStream focused;
  final List<VoiceVideoStream> otherStreams;
  final Set<String> watchedStreamIds;
  final List<VoiceParticipant> participants;
  final BroadcastSettings broadcastSettings;
  final VoiceConnectionStatus status;
  final bool cameraBusy;
  final bool compact;

  @override
  ConsumerState<FocusedStreamLayout> createState() =>
      FocusedStreamLayoutState();
}

class FocusedStreamLayoutState extends ConsumerState<FocusedStreamLayout> {
  final _viewportKey = GlobalKey<ZoomableVideoViewportState>();
  double _zoom = kMinVideoZoom;

  @override
  void didUpdateWidget(covariant FocusedStreamLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focused.streamId != widget.focused.streamId) {
      _zoom = kMinVideoZoom;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(voiceControllerProvider);
    final focused = widget.focused;
    final zoomed = _zoom > kMinVideoZoom + 0.01;
    final stripHeight = widget.compact ? 104.0 : 120.0;
    final smallStreamWidth = widget.compact ? 172.0 : 204.0;
    final participantWidth = widget.compact ? 100.0 : 114.0;

    void openFullscreen(VoiceVideoStream stream) {
      controller.setFocusedStream(stream.streamId);
      unawaited(
        openFullscreenVideo(
          context,
          roomId: widget.roomId,
          streamId: stream.streamId,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: MvRadius.brXl,
                border: Border.all(
                  color: MvColors.accent.withValues(alpha: 0.75),
                  width: 1.5,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    onSecondaryTapDown: focused.isLocal
                        ? null
                        : (d) => unawaited(
                            openStreamAudioMenu(
                              context,
                              controller,
                              focused,
                              d.globalPosition,
                              onFullscreenChanged: (value) {
                                if (value) openFullscreen(focused);
                              },
                            ),
                          ),
                    onLongPressStart: focused.isLocal
                        ? null
                        : (d) => unawaited(
                            openStreamAudioMenu(
                              context,
                              controller,
                              focused,
                              d.globalPosition,
                              onFullscreenChanged: (value) {
                                if (value) openFullscreen(focused);
                              },
                            ),
                          ),
                    child: ZoomableVideoViewport(
                      key: _viewportKey,
                      streamKey: focused.streamId,
                      onZoomChanged: (z) => setState(() => _zoom = z),
                      onDoubleTap: () => openFullscreen(focused),
                      child: buildLivekitVideo(controller, focused),
                    ),
                  ),
                  // 上部オーバーレイ: 左（種別・配信者名）と右（ズームリセット・配信ミュート・フルスクリーン・閉じる）
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 12,
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
                                decoration: BoxDecoration(
                                  color: MvColors.background.withValues(
                                    alpha: 0.86,
                                  ),
                                  borderRadius: MvRadius.brPill,
                                  border: Border.all(color: MvColors.border),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: const BoxDecoration(
                                        color: MvColors.accentSurface,
                                        borderRadius: MvRadius.brPill,
                                      ),
                                      child: Text(
                                        focused.sourceLabel(context.l10n),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: MvColors.accentText,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        focused.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: MvText.user,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (zoomed) ...[
                          Tooltip(
                            message: context.l10n.voiceZoomReset,
                            child: Material(
                              color: MvColors.accentSurface,
                              shape: const StadiumBorder(
                                side: BorderSide(color: MvColors.accentBright),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () =>
                                    _viewportKey.currentState?.resetZoom(),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${_zoom.toStringAsFixed(1)}x',
                                        style: MvText.code.copyWith(
                                          color: MvColors.accentText,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.refresh,
                                        size: 14,
                                        color: MvColors.accentText,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (focused.hasAudio) ...[
                          StreamAudioMuteButton(
                            muted: focused.isAudioMuted,
                            onPressed: () => unawaited(
                              controller.setStreamAudioMuted(
                                focused.streamId,
                                !focused.isAudioMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (canSwitchLocalCamera(
                          focused,
                          widget.status,
                          widget.broadcastSettings,
                          widget.cameraBusy,
                        )) ...[
                          StreamCameraSwitchButton(
                            key: const Key(
                              'voiceChannelView.switchCameraButton',
                            ),
                            onPressed: () => unawaited(
                              confirmAndSwitchCamera(context, ref, focused),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        StreamFullscreenButton(
                          onPressed: () => openFullscreen(focused),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: context.l10n.voiceCloseFocusedStream,
                          child: Material(
                            color: MvColors.background.withValues(alpha: 0.86),
                            shape: const CircleBorder(
                              side: BorderSide(color: MvColors.borderStrong),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => controller.setFocusedStream(null),
                              child: const SizedBox(
                                width: 36,
                                height: 36,
                                child: Icon(
                                  Icons.close,
                                  size: 18,
                                  color: MvColors.text,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 左下: ズーム操作ヒント（ズーム中のみ）
                  if (zoomed)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: MvColors.background.withValues(
                                alpha: 0.74,
                              ),
                              borderRadius: MvRadius.brPill,
                            ),
                            child: Text(
                              context.l10n.voiceZoomHint,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: MvText.dim,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        // 下部ストリップ: 未選択の他配信（小画面）＋参加者コンパクトタイル
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          child: Text(
            widget.otherStreams.isNotEmpty
                ? context.l10n.voiceOthersAndParticipants(
                    widget.otherStreams.length,
                    widget.participants.length,
                  )
                : context.l10n.voiceParticipantsTitle(
                    widget.participants.length,
                  ),
            style: MvText.dim.copyWith(color: MvColors.textSoft),
          ),
        ),
        SizedBox(
          height: stripHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            itemCount: widget.otherStreams.length + widget.participants.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              if (index < widget.otherStreams.length) {
                final s = widget.otherStreams[index];
                final watched = widget.watchedStreamIds.contains(s.streamId);
                final isLocal = s.isLocal;
                final canSwitch = canSwitchLocalCamera(
                  s,
                  widget.status,
                  widget.broadcastSettings,
                  widget.cameraBusy,
                );
                return SizedBox(
                  width: smallStreamWidth,
                  child: VideoStreamTile(
                    key: ValueKey('small:${s.streamId}'),
                    stream: s,
                    compact: true,
                    videoBuilder: watched
                        ? (_) => buildLivekitVideo(controller, s)
                        : null,
                    onSelect: watched
                        ? () => controller.setFocusedStream(s.streamId)
                        : () => controller.watchStream(s.streamId),
                    onSwitchCamera: canSwitch
                        ? () =>
                              unawaited(confirmAndSwitchCamera(context, ref, s))
                        : null,
                    onToggleAudioMute: watched && s.hasAudio
                        ? () => unawaited(
                            controller.setStreamAudioMuted(
                              s.streamId,
                              !s.isAudioMuted,
                            ),
                          )
                        : null,
                    onStopWatching: isLocal
                        ? () => unawaited(
                            stopLocalStreamWithFeedback(context, ref, s),
                          )
                        : watched
                        ? () => controller.unwatchStream(s.streamId)
                        : null,
                    onOpenAudioMenu: isLocal
                        ? null
                        : (pos) => unawaited(
                            openStreamAudioMenu(
                              context,
                              controller,
                              s,
                              pos,
                              onFullscreenChanged: (value) {
                                if (value) openFullscreen(s);
                              },
                            ),
                          ),
                  ),
                );
              }
              final p = widget.participants[index - widget.otherStreams.length];
              return SizedBox(
                width: participantWidth,
                child: ParticipantTile(
                  key: ValueKey('strip:${p.key}'),
                  participant: p,
                  compact: true,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
