// ボイスチャンネルの画面（参加者のアバターグリッドと通話コントロール）。
// ビデオ・画面共有は今回は対象外（コントロール列に追加できる構造にしてある）。

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../../app/navigation.dart';
import '../../../app/responsive.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/mv_card.dart';
import '../../../core/client_manager.dart';
import '../audio_settings.dart';
import '../voice_models.dart';
import '../voice_providers.dart';
import 'participant_tile.dart';
import 'voice_settings_page.dart';

class VoiceChannelView extends ConsumerWidget {
  const VoiceChannelView({super.key, required this.roomId, this.onOpenDrawer, this.onOpenMembers});
  final String roomId;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onOpenMembers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(clientProvider);
    final room = client.getRoomById(RoomId(roomId));
    if (room == null) return const SizedBox.shrink();
    final call = ref.watch(voiceCallStateProvider).value ?? const VoiceCallState();
    final participants = ref.watch(roomVoiceParticipantsProvider(roomId)).value ?? const [];
    final joined = call.roomId == roomId && call.isActive;
    final compact = isCompactLayout(context);
    final settings = ref.watch(audioSettingsProvider).value ?? const AudioSettings();
    final ptt = settings.inputMode == VoiceInputMode.pushToTalk;

    final statusLine = joined
        ? [
            switch (call.status) {
              VoiceConnectionStatus.connected => '接続済み',
              VoiceConnectionStatus.reconnecting => '再接続中',
              _ => '接続中',
            },
            if (call.e2ee) 'E2EE',
            '${participants.length}人',
          ].join(' ・ ')
        : participants.isEmpty
            ? '誰も参加していません'
            : '${participants.length}人が参加中';

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 60,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            if (onOpenDrawer != null) IconButton(onPressed: onOpenDrawer, icon: const Icon(Icons.menu)),
            const Icon(Icons.volume_up, color: MvColors.accentBright),
            const SizedBox(width: 8),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(room.getLocalizedDisplayname(),
                    overflow: TextOverflow.ellipsis, style: MvText.header.copyWith(fontSize: 16)),
                Text(statusLine, style: MvText.dim.copyWith(color: joined ? MvColors.accentText : MvColors.textMuted)),
              ]),
            ),
            MvRoundButton(
              icon: Icons.chat_bubble_outline,
              tooltip: 'この通話ルームのチャット',
              onPressed: () => ref.read(navProvider.notifier).setMainView(MainView.chat),
            ),
            if (onOpenMembers != null) ...[
              const SizedBox(width: 6),
              MvRoundButton(icon: Icons.group_outlined, tooltip: 'メンバー', onPressed: onOpenMembers),
            ],
          ]),
        ),
      ),
      const Divider(),
      if (call.error != null && call.roomId == roomId)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.all(10),
          decoration: const BoxDecoration(color: MvColors.dangerSurface, borderRadius: MvRadius.brLg),
          child: Text(call.error!, style: const TextStyle(fontSize: 12.5)),
        ),
      Expanded(
        child: participants.isEmpty && !joined
            ? _EmptyCall(onJoin: () => unawaited(ref.read(voiceControllerProvider).join(room)))
            : LayoutBuilder(builder: (context, c) {
                final cols = compact ? 2 : (c.maxWidth / 220).floor().clamp(2, 5);
                return GridView.builder(
                  padding: const EdgeInsets.all(16),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: compact ? 1.0 : 1.15,
                  ),
                  itemCount: participants.length,
                  itemBuilder: (_, i) => ParticipantTile(
                    key: ValueKey(participants[i].key),
                    participant: participants[i],
                    compact: compact,
                  ),
                );
              }),
      ),
      if (compact)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Material(
            color: MvColors.cardRaised,
            shape: const RoundedRectangleBorder(
                borderRadius: MvRadius.brXl, side: BorderSide(color: MvColors.border)),
            child: ListTile(
              shape: const RoundedRectangleBorder(borderRadius: MvRadius.brXl),
              leading: const Icon(Icons.chat_bubble_outline, color: MvColors.accentBright),
              title: const Text('この通話ルームのチャットを開く', style: TextStyle(fontSize: 13.5)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => ref.read(navProvider.notifier).setMainView(MainView.chat),
            ),
          ),
        ),
      _Controls(room: room, call: call, joined: joined),
      if (joined && ptt && (compact || Platform.isAndroid))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: _PttButton(pressed: call.pttPressed),
        ),
    ]);
  }
}

class _EmptyCall extends StatelessWidget {
  const _EmptyCall({required this.onJoin});
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) => Center(
        child: MvCard(
          shadow: false,
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.headset_mic_outlined, size: 44, color: MvColors.accentBright),
            const SizedBox(height: 12),
            const Text('まだ誰も通話していません', style: MvText.header),
            const SizedBox(height: 4),
            const Text('参加すると、Element Call / Element X からも同じ通話に入れます。', style: MvText.dim),
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: onJoin, icon: const Icon(Icons.call), label: const Text('通話に参加')),
          ]),
        ),
      );
}

class _Controls extends ConsumerWidget {
  const _Controls({required this.room, required this.call, required this.joined});
  final Room room;
  final VoiceCallState call;
  final bool joined;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(voiceControllerProvider);
    if (!joined) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 18, top: 6),
        child: Center(
          child: FilledButton.icon(
            onPressed: call.isActive && call.roomId != room.id
                ? () async {
                    await c.leave();
                    await c.join(room);
                  }
                : () => unawaited(c.join(room)),
            icon: const Icon(Icons.call),
            label: Text(call.isActive ? 'この通話に移動' : '通話に参加'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18, top: 6),
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        MvRoundButton(
          icon: call.selfMuted || call.selfDeafened ? Icons.mic_off : Icons.mic_none,
          tooltip: call.selfMuted ? 'ミュート解除' : 'ミュート',
          active: call.selfMuted || call.selfDeafened,
          size: 48,
          iconSize: 22,
          onPressed: () => unawaited(c.setMuted(!call.selfMuted)),
        ),
        const SizedBox(width: 14),
        MvRoundButton(
          icon: call.selfDeafened ? Icons.headset_off : Icons.headset_outlined,
          tooltip: call.selfDeafened ? 'スピーカーミュート解除' : 'スピーカーミュート',
          active: call.selfDeafened,
          size: 48,
          iconSize: 22,
          onPressed: () => unawaited(c.setDeafened(!call.selfDeafened)),
        ),
        const SizedBox(width: 14),
        MvRoundButton(
          icon: Icons.settings_outlined,
          tooltip: '音声設定',
          size: 48,
          iconSize: 22,
          onPressed: () => unawaited(openVoiceSettings(context)),
        ),
        // ここにビデオ・画面共有のボタンを追加できる（今回は対象外）。
        const SizedBox(width: 14),
        MvRoundButton(
          icon: Icons.call_end,
          tooltip: '切断',
          size: 48,
          iconSize: 22,
          background: MvColors.danger,
          foreground: Colors.white,
          onPressed: () => unawaited(c.leave()),
        ),
      ]),
    );
  }
}

/// 画面上の PTT ボタン（押している間だけ送信）。
class _PttButton extends ConsumerWidget {
  const _PttButton({required this.pressed});
  final bool pressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(voiceControllerProvider);
    return Listener(
      onPointerDown: (_) => c.setPttPressed(true),
      onPointerUp: (_) => c.setPttPressed(false),
      onPointerCancel: (_) => c.setPttPressed(false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        height: 56,
        decoration: BoxDecoration(
          gradient: pressed ? null : MvColors.accentGradient,
          color: pressed ? MvColors.accentText : null,
          borderRadius: MvRadius.brPill,
          boxShadow: pressed
              ? const [BoxShadow(color: Color(0x6686B300), blurRadius: 18)]
              : null,
        ),
        alignment: Alignment.center,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.mic, color: MvColors.onAccent),
          const SizedBox(width: 8),
          Text(pressed ? '送信中…' : '長押しで話す (Push-to-Talk)',
              style: const TextStyle(color: MvColors.onAccent, fontWeight: FontWeight.w800, fontSize: 15)),
        ]),
      ),
    );
  }
}
