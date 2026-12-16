// スペース・チャンネル・DM の作成と参加。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Visibility;
import 'package:matrix/matrix.dart' as mx show Visibility;

import '../../app/app.dart';
import '../../app/l10n.dart';
import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/app_config.dart';
import '../../core/client_manager.dart';
import '../../core/logging.dart';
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
    creationContent: kind == ChannelKind.voice
        ? {'type': AppConfig.voiceRoomType}
        : null,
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

/// 参加に使う via を決める。
///
/// m.space.child の via を優先し、空なら `!localpart:server` 形式のルーム ID の
/// ドメイン部を 1 件だけ使う。Room v12 の `!hash` 形式ではサーバーを推測
/// できないので null（サーバーに任せる）。
List<String>? resolveJoinVia(String roomId, List<String> via) {
  final normalized = normalizeSpaceVia(via);
  if (normalized.isNotEmpty) return normalized;
  final colon = roomId.indexOf(':');
  if (!roomId.startsWith('!') || colon < 0 || colon == roomId.length - 1) {
    return null;
  }
  return [roomId.substring(colon + 1)];
}

/// 同期にルームが join として現れるのを待つ購読。
///
/// [Client.waitForRoomInSync] は `onSync.stream.firstWhere` を使うため
/// 外からキャンセルできず、参加失敗やタイムアウトのたびに購読が残る。
/// ここでは自前で購読し、待機の終了時に必ず解除する。
class _RoomSyncWait {
  _RoomSyncWait(Client client, this.roomId) {
    _subscription = client.onSync.stream.listen(
      (sync) {
        if (sync.rooms?.join?.containsKey(roomId) ?? false) _complete();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_completer.isCompleted) {
          _completer.completeError(error, stackTrace);
        }
      },
      onDone: () {
        if (!_completer.isCompleted) {
          _completer.completeError(StateError('onSync が閉じられました'));
        }
      },
    );
    // wait() が呼ばれる前に onSync がエラー・終了すると、エラーが未処理の
    // 非同期例外として報告されるのを防ぐ。wait() 側では引き続き受け取れる。
    _completer.future.ignore();
  }

  final RoomId roomId;
  final _completer = Completer<void>();
  late final StreamSubscription<SyncUpdate> _subscription;

  void _complete() {
    if (!_completer.isCompleted) _completer.complete();
  }

  /// ルームが join として同期に現れるまで待つ。購読は [wait] の終了時に
  /// 必ず解除する。待機の失敗はログだけ残して続行する。
  Future<void> wait(Duration timeout) async {
    try {
      await _completer.future.timeout(timeout);
    } catch (e, s) {
      log('spaces').warning('ルーム $roomId の参加を確認できませんでした。続行します', e, s);
    } finally {
      cancel();
    }
  }

  /// 待機を打ち切り、購読を解除する。
  void cancel() {
    _complete();
    unawaited(_subscription.cancel());
  }
}

/// 参加済みのルームが同期へ現れるのを待つ。
///
/// join の応答より先に `/sync` が処理されていると、その後の sync には
/// 既存ルームが含まれず待機が永久に続く。そのため既にローカルで参加済みなら
/// 待たず、待つ場合もタイムアウトして購読を解除する。
Future<void> waitForRoomJoinInSync(
  Client client,
  RoomId roomId, {
  Duration syncTimeout = const Duration(seconds: 15),
}) async {
  if (client.getRoomById(roomId)?.membership == Membership.join) return;
  await _RoomSyncWait(client, roomId).wait(syncTimeout);
}

/// ルームに参加し、ローカルに参加済みルームが現れるまで待つ。
///
/// `/sync` のレースを避けるため同期の購読は join の前に登録する。同期が
/// 来なくてもハングしないようタイムアウト付きで待つ。
Future<RoomId> joinRoomAndWait(
  Client client,
  String roomIdOrAlias, {
  List<String>? via,
  Duration syncTimeout = const Duration(seconds: 15),
}) async {
  final knownRoomId = roomIdOrAlias.startsWith('!')
      ? RoomId(roomIdOrAlias)
      : null;
  final alreadyJoined =
      knownRoomId != null &&
      client.getRoomById(knownRoomId)?.membership == Membership.join;
  final syncWait = (knownRoomId != null && !alreadyJoined)
      ? _RoomSyncWait(client, knownRoomId)
      : null;

  final RoomId joinedId;
  try {
    joinedId = await client.joinRoom(
      roomIdOrAlias,
      via: (via == null || via.isEmpty) ? null : via,
    );
  } catch (_) {
    // 参加に失敗したら待機は不要。購読を必ず解除する。
    syncWait?.cancel();
    rethrow;
  }

  if (client.getRoomById(joinedId)?.membership == Membership.join) {
    syncWait?.cancel();
    return joinedId;
  }

  if (syncWait != null) {
    await syncWait.wait(syncTimeout);
  } else {
    // エイリアス入力など join するまでルーム ID が分からない場合。
    await waitForRoomJoinInSync(client, joinedId, syncTimeout: syncTimeout);
  }
  return joinedId;
}

/// サイドバーの未参加チャンネルに参加する。
///
/// 未参加の子スペース（カテゴリ）配下のチャンネルは、その子スペースの
/// メンバーシップが参加条件になっている（restricted）ため、先に親へ参加する。
/// 親への参加に失敗しても（public なチャンネル等）子の参加は試みる。
Future<RoomId> joinChannel(Client client, ChannelEntry ch) async {
  final parentSpaceId = ch.parentSpaceId;
  if (parentSpaceId != null && !ch.parentSpaceJoined) {
    try {
      // restricted の判定はサーバー側のメンバーシップで行われるため、
      // 親の /sync 反映は待たない（待つと子の参加まで最大 15 秒遅れる）。
      await client.joinRoom(
        parentSpaceId,
        via: resolveJoinVia(parentSpaceId, ch.parentSpaceVia),
      );
    } catch (e, s) {
      log('spaces')
          .warning('親スペース $parentSpaceId に参加できませんでした。チャンネル参加を続行します', e, s);
    }
  }
  return joinRoomAndWait(
    client,
    ch.roomId,
    via: resolveJoinVia(ch.roomId, ch.via),
  );
}

Future<void> showCreateChannelDialog(
  BuildContext context,
  WidgetRef ref, {
  required Room parent,
  ChannelKind kind = ChannelKind.text,
}) async {
  final l10n = context.l10n;
  final name = TextEditingController();
  var selected = kind;
  var encrypted = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(
          l10n.spacesCreateChannelTitle(parent.getLocalizedDisplayname()),
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<ChannelKind>(
                segments: [
                  ButtonSegment(
                    value: ChannelKind.text,
                    icon: const Icon(Icons.tag),
                    label: Text(l10n.spacesChannelKindText),
                  ),
                  ButtonSegment(
                    value: ChannelKind.voice,
                    icon: const Icon(Icons.volume_up_outlined),
                    label: Text(l10n.spacesChannelKindVoice),
                  ),
                ],
                selected: {selected},
                onSelectionChanged: (s) => setState(() => selected = s.first),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: name,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: l10n.spacesChannelNameHint,
                ),
                onSubmitted: (_) => Navigator.pop(context, true),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: encrypted,
                onChanged: (v) => setState(() => encrypted = v),
                title: Text(
                  l10n.spacesChannelEncrypted,
                  style: const TextStyle(fontSize: 13),
                ),
                subtitle: Text(
                  l10n.spacesChannelEncryptionIrreversible,
                  style: context.mvText.dim,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.spacesCreate),
          ),
        ],
      ),
    ),
  );
  final text = name.text.trim();
  name.dispose();
  if (ok != true || text.isEmpty) return;
  try {
    final client = ref.read(clientProvider);
    final id = await createChannel(
      client,
      parent: parent,
      name: text,
      kind: selected,
      encrypted: encrypted,
    );
    await waitForRoomJoinInSync(client, id);
    ref
        .read(navProvider.notifier)
        .openRoom(
          id,
          view: selected == ChannelKind.voice ? MainView.voice : MainView.chat,
        );
  } catch (e) {
    _toast(l10n.spacesCreateChannelFailed('$e'));
  }
}

/// スペースの作成・参加。
Future<void> showAddSpaceDialog(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final create = TextEditingController();
  final join = TextEditingController();
  final result = await showDialog<(bool, String)>(
    context: context,
    builder: (context) => DefaultTabController(
      length: 2,
      child: AlertDialog(
        title: Text(l10n.spacesTitle),
        content: SizedBox(
          width: 420,
          height: 170,
          child: Column(
            children: [
              TabBar(
                tabs: [
                  Tab(text: l10n.spacesTabCreate),
                  Tab(text: l10n.spacesTabJoin),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: TabBarView(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: create,
                          decoration: InputDecoration(
                            hintText: l10n.spacesNameHint,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () =>
                              Navigator.pop(context, (true, create.text)),
                          child: Text(l10n.spacesCreate),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: join,
                          decoration: InputDecoration(
                            hintText: l10n.spacesJoinHint,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () =>
                              Navigator.pop(context, (false, join.text)),
                          child: Text(l10n.spacesJoin),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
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
      id = await client.createSpace(
        name: result.$2.trim(),
        visibility: mx.Visibility.private,
        waitForSync: true,
      );
    } else {
      id = await joinByAddress(client, result.$2);
    }
    ref.read(navProvider.notifier).selectSpace(id);
  } catch (e) {
    _toast(l10n.spacesActionFailed('$e'));
  }
}

/// `#alias:server`、`!id:server`、matrix.to のリンクで参加する。
Future<RoomId> joinByAddress(Client client, String input) async {
  var s = input.trim();
  final via = <String>[];
  final link = Uri.tryParse(s);
  if (link != null && link.host == 'matrix.to') {
    final frag = Uri.parse(
      link.fragment.startsWith('/')
          ? link.fragment.substring(1)
          : link.fragment,
    );
    s = Uri.decodeComponent(frag.path);
    via.addAll(frag.queryParametersAll['via'] ?? const []);
  }
  return joinRoomAndWait(client, s, via: via.isEmpty ? null : via);
}

/// DM を開始する（既にあればそれを開く）。
Future<void> showStartDirectChatDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final l10n = context.l10n;
  final c = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.spacesDmTitle),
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
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.spacesDmStart),
        ),
      ],
    ),
  );
  final mxid = c.text.trim();
  c.dispose();
  if (ok != true || !mxid.isValidMatrixIdStrict() || !mxid.startsWith('@')) {
    if (ok == true) _toast(l10n.spacesDmInvalidUserId);
    return;
  }
  try {
    final client = ref.read(clientProvider);
    final id = await client.startDirectChat(
      UserId(mxid),
      enableEncryption: client.encryptionEnabled,
    );
    ref.read(navProvider.notifier)
      ..selectSpace(null)
      ..openRoom(id);
  } catch (e) {
    _toast(l10n.spacesDmStartFailed('$e'));
  }
}

/// スペース階層 API で、まだ参加していない子ルームの情報を取得する。
final spaceHierarchyProvider = FutureProvider.autoDispose
    .family<Map<String, SpaceRoomInfo>, String>((ref, spaceId) async {
      final client = ref.watch(clientProvider);
      try {
        final res = await client.getSpaceHierarchy(
          RoomId(spaceId),
          maxDepth: 2,
          limit: 200,
        );
        return {for (final r in res.rooms) r.roomId: hierarchyChunkToInfo(r)};
      } catch (_) {
        return const {};
      }
    });
