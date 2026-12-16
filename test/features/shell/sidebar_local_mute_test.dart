// サイドバーのボイスチャンネル参加者にローカルミュートを表示するウィジェットテスト（#119）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix_voice/features/shell/channel_sidebar.dart';
import 'package:matrix_voice/features/spaces/space_tree.dart';
import 'package:matrix_voice/features/voice/voice_models.dart';
import 'package:matrix_voice/features/voice/voice_providers.dart';
import 'package:matrix_voice/l10n/generated/app_localizations.dart';

const _roomId = '!voice:example.org';
const _localMute = 'ローカルミュート（自分だけ消音）';

Future<void> _pump(
  WidgetTester tester,
  List<VoiceParticipant> participants,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        voiceCallStateProvider.overrideWith(
          (ref) => Stream.value(const VoiceCallState()),
        ),
        roomVoiceParticipantsProvider(_roomId)
            .overrideWith((ref) => Stream.value(participants)),
      ],
      child: const MaterialApp(
        locale: Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: VoiceChannelTile(
              entry: ChannelEntry(
                roomId: _roomId,
                name: '雑談ボイス',
                kind: ChannelKind.voice,
                joined: true,
              ),
              selected: false,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

VoiceParticipant _p(
  String name, {
  double volume = kDefaultParticipantVolume,
  bool isLocal = false,
  bool isSpeaking = false,
  bool isMuted = false,
  bool isDeafened = false,
}) => VoiceParticipant(
  userId: '@$name:example.org',
  deviceId: 'DEV',
  displayName: name,
  volume: volume,
  isLocal: isLocal,
  isSpeaking: isSpeaking,
  isMuted: isMuted,
  isDeafened: isDeafened,
);

void main() {
  testWidgets('ローカルミュートした相手にだけアイコンを出す', (tester) async {
    await _pump(tester, [_p('alice', volume: 0), _p('bob')]);

    expect(find.byTooltip(_localMute), findsOneWidget);
    expect(find.byIcon(Icons.volume_off), findsOneWidget);
  });

  testWidgets('ローカルミュートした相手が発話中でもアイコンを出し、発話中タグは出さない', (tester) async {
    await _pump(tester, [_p('alice', volume: 0, isSpeaking: true)]);

    expect(find.byIcon(Icons.volume_off), findsOneWidget);
    expect(find.text('発話中'), findsNothing);
  });

  testWidgets('ローカルミュートしていない相手の発話中タグはこれまでどおり', (tester) async {
    await _pump(tester, [_p('bob', isSpeaking: true)]);

    expect(find.text('発話中'), findsOneWidget);
    expect(find.byIcon(Icons.volume_off), findsNothing);
  });

  testWidgets('相手のマイクミュート・スピーカーミュートと並べて出す', (tester) async {
    await _pump(tester, [
      _p('alice', volume: 0, isMuted: true),
      _p('carol', volume: 0, isDeafened: true),
    ]);

    expect(find.byIcon(Icons.volume_off), findsNWidgets(2));
    expect(find.byIcon(Icons.mic_off), findsOneWidget);
    expect(find.byIcon(Icons.headset_off), findsOneWidget);
  });

  testWidgets('自分自身には出さない', (tester) async {
    await _pump(tester, [_p('me', volume: 0, isLocal: true)]);

    expect(find.byIcon(Icons.volume_off), findsNothing);
  });
}
