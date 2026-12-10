// スペース・チャンネル・DM の作成と参加。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Visibility;
import 'package:matrix/matrix.dart' as mx show Visibility;

import '../../app/app.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/app_config.dart';
import '../../core/client_manager.dart';
import 'space_tree.dart';

void _toast(String text) =>
    rootMessengerKey.currentState?.showSnackBar(SnackBar(content: Text(text)));

/// チャンネルを作成し、スペースの子として登録する。
/// ボイスチャンネルは Element の「ビデオルーム」と同じルームタイプにする。
Future<RoomId> createChannel(
  Client client, {
  required Room parent,
  required String name,
  required ChannelKind kind,
  bool encrypted = true,
  String? topic,
}) async {
  final initialState = <StateEvent>[
    if (encrypted)
      StateEvent(
        type: EventTypes.Encryption,
        content: {'algorithm': AlgorithmTypes.megolmV1AesSha2},
      ),
    // スペースのメンバーなら参加できるようにする（restricted、ルームバージョン 8 以上）。
    StateEvent(
      type: EventTypes.RoomJoinRules,
      content: {
        'join_rule': 'restricted',
        'allow': [
          {'type': 'm.room_membership', 'room_id': parent.id},
        ],
      },
    ),
    StateEvent(
      type: EventTypes.SpaceParent,
      stateKey: parent.id,
      content: {
        'via': [client.userID!.domain],
        'canonical': true,
      },
    ),
  ];
  final roomId = await client.createRoom(
    name: name,
    topic: topic,
    preset: CreateRoomPreset.privateChat,
    creationContent:
        kind == ChannelKind.voice ? {'type': AppConfig.voiceRoomType} : null,
    initialState: initialState,
    powerLevelContentOverride: kind == ChannelKind.voice
        ? {
            'events': {
              // 通話のメンバーシップは誰でも送れるようにする（Element Call と同じ）。
              'org.matrix.msc3401.call.member': 0,
              'org.matrix.msc3401.call': 100,
            },
          }
        : null,
  );
  await parent.setSpaceChild(roomId);
  return roomId;
}

Future<void> showCreateChannelDialog(
  BuildContext context,
  WidgetRef ref, {
  required Room parent,
  ChannelKind kind = ChannelKind.text,
}) async {
  final name = TextEditingController();
  var selected = kind;
  var encrypted = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('「${parent.getLocalizedDisplayname()}」にチャンネルを作成'),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<ChannelKind>(
              segments: const [
                ButtonSegment(value: ChannelKind.text, icon: Icon(Icons.tag), label: Text('テキスト')),
                ButtonSegment(value: ChannelKind.voice, icon: Icon(Icons.volume_up_outlined), label: Text('ボイス')),
              ],
              selected: {selected},
              onSelectionChanged: (s) => setState(() => selected = s.first),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(hintText: 'チャンネル名'),
              onSubmitted: (_) => Navigator.pop(context, true),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: encrypted,
              onChanged: (v) => setState(() => encrypted = v),
              title: const Text('エンドツーエンド暗号化', style: TextStyle(fontSize: 13)),
              subtitle: const Text('あとから無効にはできません', style: MvText.dim),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('作成')),
        ],
      ),
    ),
  );
  final text = name.text.trim();
  name.dispose();
  if (ok != true || text.isEmpty) return;
  try {
    final client = ref.read(clientProvider);
    final id = await createChannel(client,
        parent: parent, name: text, kind: selected, encrypted: encrypted);
    await client.waitForRoomInSync(id, join: true);
    ref.read(navProvider.notifier).openRoom(id,
        view: selected == ChannelKind.voice ? MainView.voice : MainView.chat);
  } catch (e) {
    _toast('チャンネルを作成できませんでした: $e');
  }
}

/// スペースの作成・参加。
Future<void> showAddSpaceDialog(BuildContext context, WidgetRef ref) async {
  final create = TextEditingController();
  final join = TextEditingController();
  final result = await showDialog<(bool, String)>(
    context: context,
    builder: (context) => DefaultTabController(
      length: 2,
      child: AlertDialog(
        title: const Text('スペース'),
        content: SizedBox(
          width: 420,
          height: 170,
          child: Column(children: [
            const TabBar(tabs: [Tab(text: '作成する'), Tab(text: '参加する')]),
            const SizedBox(height: 16),
            Expanded(
              child: TabBarView(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(controller: create, decoration: const InputDecoration(hintText: 'スペースの名前（例: 開発チーム）')),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => Navigator.pop(context, (true, create.text)), child: const Text('作成')),
                ]),
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextField(controller: join, decoration: const InputDecoration(hintText: '#space:matrix.org または https://matrix.to/#/…')),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => Navigator.pop(context, (false, join.text)), child: const Text('参加')),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    ),
  );
  create.dispose();
  join.dispose();
  if (result == null || result.$2.trim().isEmpty) return;
  final client = ref.read(clientProvider);
  try {
    final RoomId id;
    if (result.$1) {
      id = await client.createSpace(name: result.$2.trim(), visibility: mx.Visibility.private, waitForSync: true);
    } else {
      id = await joinByAddress(client, result.$2);
    }
    ref.read(navProvider.notifier).selectSpace(id);
  } catch (e) {
    _toast('できませんでした: $e');
  }
}

/// `#alias:server`、`!id:server`、matrix.to のリンクで参加する。
Future<RoomId> joinByAddress(Client client, String input) async {
  var s = input.trim();
  final via = <String>[];
  final link = Uri.tryParse(s);
  if (link != null && link.host == 'matrix.to') {
    final frag = Uri.parse(link.fragment.startsWith('/') ? link.fragment.substring(1) : link.fragment);
    s = Uri.decodeComponent(frag.path);
    via.addAll(frag.queryParametersAll['via'] ?? const []);
  }
  final id = await client.joinRoom(s, via: via.isEmpty ? null : via);
  await client.waitForRoomInSync(id, join: true);
  return id;
}

/// DM を開始する（既にあればそれを開く）。
Future<void> showStartDirectChatDialog(BuildContext context, WidgetRef ref) async {
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('ダイレクトメッセージ'),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(hintText: '@user:matrix.org'),
          onSubmitted: (_) => Navigator.pop(context, true),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('キャンセル')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('開始')),
      ],
    ),
  );
  final mxid = c.text.trim();
  c.dispose();
  if (ok != true || !mxid.isValidMatrixIdStrict() || !mxid.startsWith('@')) {
    if (ok == true) _toast('ユーザー ID は @user:server の形式で入力してください');
    return;
  }
  try {
    final client = ref.read(clientProvider);
    final id = await client.startDirectChat(UserId(mxid), enableEncryption: client.encryptionEnabled);
    ref.read(navProvider.notifier)
      ..selectSpace(null)
      ..openRoom(id);
  } catch (e) {
    _toast('DM を開始できませんでした: $e');
  }
}

/// スペース階層 API で、まだ参加していない子ルームの情報を取得する。
final spaceHierarchyProvider =
    FutureProvider.autoDispose.family<Map<String, SpaceRoomInfo>, String>((ref, spaceId) async {
  final client = ref.watch(clientProvider);
  try {
    final res = await client.getSpaceHierarchy(RoomId(spaceId), maxDepth: 2, limit: 200);
    return {for (final r in res.rooms) r.roomId: hierarchyChunkToInfo(r)};
  } catch (_) {
    return const {};
  }
});
