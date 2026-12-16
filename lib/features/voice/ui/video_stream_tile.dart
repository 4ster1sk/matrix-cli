// ビデオ配信（画面共有・カメラ）のサムネイル／小画面カードとオーバーレイ操作ボタン。
// 右クリック（モバイルは長押し）で配信音声の音量・ミュート・フルスクリーンの
// ポップオーバーを開く。一覧カードのタップは拡大表示への選択に使う。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_avatar.dart';
import '../voice_models.dart';

/// 未選択配信の一覧カード／小画面ストリップ用タイル。
///
/// [videoBuilder] が null の場合はライブ映像を描画せず、視聴開始用の
/// プレースホルダ（「視聴する」ピル付き）を表示する。
class VideoStreamTile extends StatelessWidget {
  const VideoStreamTile({
    super.key,
    required this.stream,
    this.videoBuilder,
    required this.onSelect,
    this.onToggleAudioMute,
    this.onOpenAudioMenu,
    this.onFullscreen,
    this.onStopWatching,
    this.onSwitchCamera,
    this.compact = false,
  });

  final VoiceVideoStream stream;
  final WidgetBuilder? videoBuilder;
  final VoidCallback onSelect;
  final VoidCallback? onToggleAudioMute;
  final ValueChanged<Offset>? onOpenAudioMenu;

  /// 右上のフルスクリーンボタンを押したときの動作。null ならボタンを出さない。
  final VoidCallback? onFullscreen;

  /// 視聴中タイル右上の「視聴を終了（×）」ボタンを押したときの動作。null なら出さない。
  ///
  /// ローカル配信では「カメラをオフ」「画面共有を停止」として使う。
  final VoidCallback? onStopWatching;

  /// ローカルカメラ配信の向きを切り替えるボタン。null なら出さない。
  final VoidCallback? onSwitchCamera;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final radius = compact ? MvRadius.brLg : MvRadius.brXl;
    final isPlaceholder = videoBuilder == null;
    final showAudioMute =
        !isPlaceholder && stream.hasAudio && onToggleAudioMute != null;
    final showStopWatching = !isPlaceholder && onStopWatching != null;
    final showSwitchCamera = !isPlaceholder && onSwitchCamera != null;
    final nameLabel = stream.isLocal && stream.cameraFacing != null
        ? '${stream.displayName} '
              '(${switch (stream.cameraFacing!) {
                VoiceCameraFacing.back => context.l10n.voiceCameraFacingBack,
                VoiceCameraFacing.front => context.l10n.voiceCameraFacingFront,
              }})'
        : stream.displayName;
    final card = Material(
      color: isPlaceholder
          ? context.mvColors.cardRaised
          : context.mvColors.background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: context.mvColors.borderStrong, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: isPlaceholder,
            label: isPlaceholder
                ? '${stream.displayName} ${context.l10n.voiceStreamWatch}'
                : null,
            excludeSemantics: isPlaceholder,
            child: InkWell(
              onTap: onSelect,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (videoBuilder != null)
                    videoBuilder!(context)
                  else
                    _StreamPlaceholderBody(stream: stream, compact: compact),
                  // 左上: 配信種別バッジ
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 8 : 10,
                        vertical: compact ? 2 : 3,
                      ),
                      decoration: BoxDecoration(
                        color: context.mvColors.background.withValues(
                          alpha: 0.84,
                        ),
                        borderRadius: MvRadius.brPill,
                      ),
                      child: Text(
                        stream.sourceLabel(context.l10n),
                        style: TextStyle(
                          fontSize: compact ? 10 : 11,
                          fontWeight: FontWeight.w700,
                          color: context.mvColors.accentText,
                        ),
                      ),
                    ),
                  ),
                  // 下部: 配信者名
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 8 : 10,
                          vertical: compact ? 2 : 4,
                        ),
                        decoration: BoxDecoration(
                          color: context.mvColors.background.withValues(
                            alpha: 0.86,
                          ),
                          borderRadius: MvRadius.brPill,
                        ),
                        child: Text(
                          nameLabel,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 11 : 12,
                            fontWeight: FontWeight.w700,
                            color: context.mvColors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 右上: カメラ切替・配信音声ミュート・フルスクリーン・視聴終了（InkWell / Semantics の外に置き入れ子を避ける）
          if (showSwitchCamera ||
              showAudioMute ||
              onFullscreen != null ||
              showStopWatching)
            Positioned(
              right: 8,
              top: 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showSwitchCamera)
                    StreamCameraSwitchButton(
                      key: const Key('voiceChannelView.switchCameraButton'),
                      compact: compact,
                      onPressed: onSwitchCamera!,
                    ),
                  if (showAudioMute) ...[
                    if (showSwitchCamera) const SizedBox(width: 6),
                    StreamAudioMuteButton(
                      muted: stream.isAudioMuted,
                      compact: compact,
                      onPressed: onToggleAudioMute!,
                    ),
                  ],
                  if (onFullscreen != null) ...[
                    if (showSwitchCamera || showAudioMute)
                      const SizedBox(width: 6),
                    StreamFullscreenButton(
                      compact: compact,
                      onPressed: onFullscreen!,
                    ),
                  ],
                  if (showStopWatching) ...[
                    if (showSwitchCamera ||
                        showAudioMute ||
                        onFullscreen != null)
                      const SizedBox(width: 6),
                    StreamStopWatchingButton(
                      compact: compact,
                      tooltip: stream.isLocal
                          ? switch (stream.source) {
                              VoiceVideoSource.camera =>
                                context.l10n.voiceCameraStop,
                              VoiceVideoSource.screenShare =>
                                context.l10n.voiceScreenShareStop,
                            }
                          : null,
                      onPressed: onStopWatching!,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
    if (onOpenAudioMenu == null) return card;
    return GestureDetector(
      onSecondaryTapDown: (d) => onOpenAudioMenu!(d.globalPosition),
      onLongPressStart: (d) => onOpenAudioMenu!(d.globalPosition),
      child: card,
    );
  }
}

class _StreamPlaceholderBody extends StatelessWidget {
  const _StreamPlaceholderBody({required this.stream, required this.compact});

  final VoiceVideoStream stream;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final avatarSize = compact ? 24.0 : 44.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, compact ? 16 : 24, 8, compact ? 18 : 28),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (stream.avatarUrl != null)
                MvAvatar(
                  name: stream.displayName,
                  seed: stream.userId,
                  mxc: stream.avatarUrl,
                  size: avatarSize,
                )
              else
                Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    color: context.mvColors.background,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    stream.source == VoiceVideoSource.screenShare
                        ? Icons.screen_share_outlined
                        : Icons.videocam_outlined,
                    size: compact ? 15 : 22,
                    color: context.mvColors.textSoft,
                  ),
                ),
              SizedBox(height: compact ? 4 : 8),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 8 : 12,
                  vertical: compact ? 2 : 4,
                ),
                decoration: BoxDecoration(
                  color: context.mvColors.accentSurface,
                  borderRadius: MvRadius.brPill,
                  border: Border.all(color: context.mvColors.accentBright),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.play_arrow_rounded,
                      size: compact ? 13 : 16,
                      color: context.mvColors.accentText,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      context.l10n.voiceStreamWatch,
                      style: TextStyle(
                        fontSize: compact ? 10.5 : 12,
                        fontWeight: FontWeight.w700,
                        color: context.mvColors.accentText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 配信音声のみをローカルミュート／解除する丸ボタン。
class StreamAudioMuteButton extends StatelessWidget {
  const StreamAudioMuteButton({
    super.key,
    required this.muted,
    required this.onPressed,
    this.compact = false,
  });

  final bool muted;
  final VoidCallback onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 32.0 : 36.0;
    final label = muted
        ? context.l10n.voiceStreamAudioUnmute
        : context.l10n.voiceStreamAudioMute;
    return Semantics(
      button: true,
      toggled: muted,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: muted
              ? context.mvColors.dangerSurface
              : context.mvColors.background.withValues(alpha: 0.84),
          shape: CircleBorder(
            side: BorderSide(
              color: muted
                  ? context.mvColors.danger
                  : context.mvColors.borderStrong,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                muted ? Icons.volume_off : Icons.volume_up,
                size: compact ? 16 : 18,
                color: muted ? context.mvColors.danger : context.mvColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 配信をフルスクリーンで表示する丸ボタン。
///
/// フルスクリーン表示中は [fullscreen] を true にして終了アイコンを出す。
class StreamFullscreenButton extends StatelessWidget {
  const StreamFullscreenButton({
    super.key,
    required this.onPressed,
    this.fullscreen = false,
    this.compact = false,
  });

  final VoidCallback onPressed;
  final bool fullscreen;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 32.0 : 36.0;
    final label = fullscreen
        ? context.l10n.voiceExitFullscreen
        : context.l10n.voiceEnterFullscreen;
    return Semantics(
      button: true,
      toggled: fullscreen,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: context.mvColors.background.withValues(alpha: 0.84),
          shape: CircleBorder(
            side: BorderSide(color: context.mvColors.borderStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                size: compact ? 16 : 18,
                color: context.mvColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ローカルカメラ配信の向きを切り替える丸ボタン。
///
/// [onPressed] が null のときはグレーアウトして押せなくする（切替処理中など）。
class StreamCameraSwitchButton extends StatelessWidget {
  const StreamCameraSwitchButton({
    super.key,
    required this.onPressed,
    this.compact = false,
  });

  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 32.0 : 36.0;
    final enabled = onPressed != null;
    final label = context.l10n.voiceCameraSwitch;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: context.mvColors.background.withValues(alpha: 0.84),
          shape: CircleBorder(
            side: BorderSide(color: context.mvColors.borderStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                Icons.cameraswitch_outlined,
                size: compact ? 16 : 18,
                color: enabled
                    ? context.mvColors.text
                    : context.mvColors.textDim,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 配信の視聴（購読）を終了する丸ボタン。ローカルカメラでは「カメラをオフ」に使う。
class StreamStopWatchingButton extends StatelessWidget {
  const StreamStopWatchingButton({
    super.key,
    required this.onPressed,
    this.compact = false,
    this.tooltip,
  });

  final VoidCallback onPressed;
  final bool compact;

  /// ツールチップの文言。null なら「視聴を終了」。
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 32.0 : 36.0;
    final label = tooltip ?? context.l10n.voiceStreamStopWatching;
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: context.mvColors.background.withValues(alpha: 0.84),
          shape: CircleBorder(
            side: BorderSide(color: context.mvColors.borderStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                Icons.close,
                size: compact ? 16 : 18,
                color: context.mvColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 配信音声の音量（0〜200%）とローカルミュートを調整するポップオーバーを表示する。
///
/// [isFullscreen] はポップオーバーを開いた時点でフルスクリーン表示中かどうか。
/// チェックを変更するとダイアログを閉じ、次のフレームで [onFullscreenChanged] を
/// 呼ぶ（フルスクリーンのルートを二重に pop しないため）。
Future<void> showStreamAudioVolumePopover(
  BuildContext context, {
  required VoiceVideoStream stream,
  required Offset position,
  required ValueChanged<double> onVolumeChanged,
  required ValueChanged<bool> onMuteChanged,
  bool isFullscreen = false,
  ValueChanged<bool>? onFullscreenChanged,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.transparent,
    builder: (context) {
      final size = MediaQuery.sizeOf(context);
      return Stack(
        children: [
          Positioned(
            left: position.dx.clamp(8.0, math.max(8.0, size.width - 276)),
            // 音量スライダー＋ミュート＋フルスクリーンのチェックボックスが収まる高さ。
            top: position.dy.clamp(8.0, math.max(8.0, size.height - 250)),
            child: Material(
              color: Colors.transparent,
              child: _StreamVolumePopover(
                stream: stream,
                onVolumeChanged: onVolumeChanged,
                onMuteChanged: onMuteChanged,
                isFullscreen: isFullscreen,
                onFullscreenChanged: onFullscreenChanged,
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _StreamVolumePopover extends StatefulWidget {
  const _StreamVolumePopover({
    required this.stream,
    required this.onVolumeChanged,
    required this.onMuteChanged,
    required this.isFullscreen,
    required this.onFullscreenChanged,
  });

  final VoiceVideoStream stream;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<bool> onMuteChanged;
  final bool isFullscreen;
  final ValueChanged<bool>? onFullscreenChanged;

  @override
  State<_StreamVolumePopover> createState() => _StreamVolumePopoverState();
}

class _StreamVolumePopoverState extends State<_StreamVolumePopover> {
  late double _volume = clampParticipantVolume(widget.stream.audioVolume);
  late bool _muted = widget.stream.isAudioMuted;

  void _setVolume(double v) {
    final rounded = clampParticipantVolume((v * 100).round() / 100);
    setState(() => _volume = rounded);
    widget.onVolumeChanged(rounded);
  }

  @override
  Widget build(BuildContext context) {
    final boosted = !_muted && _volume > kDefaultParticipantVolume;
    return Container(
      width: 268,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: context.mvColors.cardRaised,
        borderRadius: MvRadius.brLg,
        border: Border.all(
          color: context.mvColors.accent.withValues(alpha: 0.6),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.voiceStreamVolume(widget.stream.displayName),
                    overflow: TextOverflow.ellipsis,
                    style: context.mvText.user,
                  ),
                ),
                if (widget.stream.hasAudio)
                  Text(
                    '${(_volume * 100).round()}%',
                    style: boosted
                        ? context.mvText.code.copyWith(
                            color: context.mvColors.warning,
                          )
                        : context.mvText.code,
                  ),
              ],
            ),
            if (!widget.stream.hasAudio) ...[
              const SizedBox(height: 8),
              Text(context.l10n.voiceNoStreamAudio, style: context.mvText.dim),
            ] else ...[
              Slider(
                min: kMinParticipantVolume,
                max: kMaxParticipantVolume,
                value: _volume,
                // ミュート中も音量は変えられる（#85）。解除したときにこの音量で鳴る。
                // ミュート中であることが分かるよう、色だけ落とす。
                activeColor: _muted
                    ? context.mvColors.textMuted
                    : (boosted ? context.mvColors.warning : null),
                onChanged: _setVolume,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('0%', style: context.mvText.handle),
                    InkWell(
                      borderRadius: MvRadius.brSm,
                      onTap: () => _setVolume(kDefaultParticipantVolume),
                      child: Tooltip(
                        message: context.l10n.voiceReset100,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            '100%',
                            style: context.mvText.handle.copyWith(
                              color: context.mvColors.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Text('200%', style: context.mvText.handle),
                  ],
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _muted,
                onChanged: (v) {
                  final next = v ?? false;
                  setState(() => _muted = next);
                  widget.onMuteChanged(next);
                },
                title: Text(
                  context.l10n.voiceStreamAudioMute,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ],
            if (widget.onFullscreenChanged != null)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: widget.isFullscreen,
                onChanged: (v) {
                  final next = v ?? false;
                  final callback = widget.onFullscreenChanged;
                  // このダイアログだけを閉じ、フルスクリーン側の pop と競合させない。
                  Navigator.of(context).pop();
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => callback?.call(next),
                  );
                },
                title: Text(
                  context.l10n.voiceFullscreen,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
