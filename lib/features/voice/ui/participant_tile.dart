// 通話画面の参加者カード（映像なしのアバタータイル）。
// 右クリック（モバイルは長押し）で参加者ごとの音量調整。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_avatar.dart';
import '../voice_models.dart';
import '../voice_providers.dart';

class ParticipantTile extends ConsumerWidget {
  const ParticipantTile({
    super.key,
    required this.participant,
    this.compact = false,
    this.enableAudioMenu = true,
  });
  final VoiceParticipant participant;
  final bool compact;
  final bool enableAudioMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = participant;
    final speaking = p.isSpeaking;
    final avatarSize = compact ? 64.0 : 72.0;
    final tile = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        color: speaking
            ? context.mvColors.accentSurface.withValues(alpha: 0.55)
            : context.mvColors.cardRaised,
        borderRadius: MvRadius.brCard,
        border: Border.all(
          color: speaking
              ? context.mvColors.accentBright
              : context.mvColors.border,
          width: speaking ? 2 : 1,
        ),
      ),
      child: Stack(
        children: [
          Center(
            child: MvAvatar(
              name: p.displayName,
              seed: p.userId,
              mxc: p.avatarUrl,
              size: avatarSize,
            ),
          ),
          Positioned(
            left: 10,
            bottom: 10,
            right: _statusIconCount(p) > 1 ? 70 : 44,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: speaking
                      ? context.mvColors.accentSurface
                      : context.mvColors.background.withValues(alpha: 0.85),
                  borderRadius: MvRadius.brPill,
                ),
                child: Text(
                  p.isLocal
                      ? context.l10n.voiceSelfName(p.displayName)
                      : p.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: speaking
                        ? context.mvColors.accentText
                        : context.mvColors.text,
                  ),
                ),
              ),
            ),
          ),
          Positioned(right: 10, bottom: 10, child: _StatusIcon(p: p)),
          if (p.quality == VoiceQuality.poor)
            Positioned(
              right: 10,
              top: 10,
              child: Tooltip(
                message: context.l10n.voicePoorConnection,
                child: Icon(
                  Icons.network_check,
                  size: 16,
                  color: context.mvColors.warning,
                ),
              ),
            ),
          if (speaking)
            Positioned(
              right: 10,
              top: 10,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: context.mvColors.accentBright,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );

    if (p.isLocal || !enableAudioMenu) return tile;
    return GestureDetector(
      onSecondaryTapDown: (d) =>
          unawaited(_showVolume(context, ref, d.globalPosition)),
      onLongPressStart: (d) =>
          unawaited(_showVolume(context, ref, d.globalPosition)),
      child: tile,
    );
  }

  Future<void> _showVolume(
    BuildContext context,
    WidgetRef ref,
    Offset position,
  ) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (context) {
        final size = MediaQuery.sizeOf(context);
        return Stack(
          children: [
            Positioned(
              left: position.dx.clamp(8.0, math.max(8.0, size.width - 268)),
              top: position.dy.clamp(8.0, math.max(8.0, size.height - 230)),
              child: Material(
                color: Colors.transparent,
                child: _VolumePopover(participant: participant),
              ),
            ),
          ],
        );
      },
    );
  }
}

bool _isLocallyMuted(VoiceParticipant p) => !p.isLocal && p.volume == 0;

int _statusIconCount(VoiceParticipant p) =>
    (_isLocallyMuted(p) ? 1 : 0) + (p.isDeafened || p.isMuted ? 1 : 0);

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.p});
  final VoiceParticipant p;

  @override
  Widget build(BuildContext context) {
    final colors = context.mvColors;
    final neutralBackground = colors.background.withValues(alpha: 0.85);
    final badges = <Widget>[
      if (_isLocallyMuted(p))
        _StatusBadge(
          icon: Icons.volume_off,
          foreground: colors.danger,
          background: colors.dangerSurface,
        ),
      if (p.isDeafened)
        _StatusBadge(
          icon: Icons.headset_off,
          foreground: colors.textSoft,
          background: neutralBackground,
        )
      else if (p.isMuted)
        _StatusBadge(
          icon: Icons.mic_off,
          foreground: colors.textSoft,
          background: neutralBackground,
        ),
    ];
    if (badges.isEmpty) {
      return p.isSpeaking
          ? Icon(
              Icons.graphic_eq,
              size: 18,
              color: context.mvColors.accentBright,
            )
          : const SizedBox.shrink();
    }
    if (badges.length == 1) return badges.single;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [badges[0], const SizedBox(width: 4), badges[1]],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.icon,
    required this.foreground,
    required this.background,
  });
  final IconData icon;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(color: background, shape: BoxShape.circle),
    child: Icon(icon, size: 14, color: foreground),
  );
}

class _VolumePopover extends ConsumerStatefulWidget {
  const _VolumePopover({required this.participant});
  final VoiceParticipant participant;

  @override
  ConsumerState<_VolumePopover> createState() => _VolumePopoverState();
}

class _VolumePopoverState extends ConsumerState<_VolumePopover> {
  late double _volume = widget.participant.volume == 0
      ? kDefaultParticipantVolume
      : clampParticipantVolume(widget.participant.volume);
  late bool _muted = widget.participant.volume == 0;
  late bool _noiseSuppression = widget.participant.noiseSuppression;

  Future<void> _apply() => ref
      .read(voiceControllerProvider)
      .setParticipantVolume(
        widget.participant.userId,
        widget.participant.deviceId,
        _muted ? 0 : _volume,
      );

  Future<void> _applyNoiseSuppression(bool enabled) => ref
      .read(voiceControllerProvider)
      .setParticipantNoiseSuppression(
        widget.participant.userId,
        widget.participant.deviceId,
        enabled,
      );

  void _setVolume(double v) {
    final rounded = clampParticipantVolume((v * 100).round() / 100);
    setState(() => _volume = rounded);
    unawaited(_apply());
  }

  @override
  Widget build(BuildContext context) {
    final boosted = !_muted && _volume > kDefaultParticipantVolume;
    return Container(
      width: 260,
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
                    context.l10n.voiceUserVolume(
                      widget.participant.displayName,
                    ),
                    overflow: TextOverflow.ellipsis,
                    style: context.mvText.user,
                  ),
                ),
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
            Slider(
              min: kMinParticipantVolume,
              max: kMaxParticipantVolume,
              value: _volume,
              activeColor: boosted ? context.mvColors.warning : null,
              onChanged: _muted ? null : _setVolume,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('0%', style: context.mvText.handle),
                  InkWell(
                    borderRadius: MvRadius.brSm,
                    onTap: _muted
                        ? null
                        : () => _setVolume(kDefaultParticipantVolume),
                    child: Tooltip(
                      message: context.l10n.voiceReset100,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          '100%',
                          style: _muted
                              ? context.mvText.handle
                              : context.mvText.handle.copyWith(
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
                setState(() => _muted = v ?? false);
                unawaited(_apply());
              },
              title: Text(
                context.l10n.voiceLocalMute,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
            CheckboxListTile(
              key: const Key('participantPopover.noiseSuppression'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _noiseSuppression,
              onChanged: (v) {
                final next = v ?? false;
                setState(() => _noiseSuppression = next);
                unawaited(_applyNoiseSuppression(next));
              },
              title: Text(
                context.l10n.voiceNoiseRemoval,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
