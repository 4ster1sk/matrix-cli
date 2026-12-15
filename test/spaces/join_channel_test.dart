// サイドバーからのチャンネル参加（Issue #99）のテスト。

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/features/spaces/space_actions.dart';
import 'package:matrix_voice/features/spaces/space_tree.dart';
import 'package:mocktail/mocktail.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

const _roomId = '!ch:example.org';

void main() {
  late _MockClient client;

  setUpAll(() {
    registerFallbackValue(<String>[]);
    registerFallbackValue(const RoomId('!fallback:example.org'));
  });

  setUp(() {
    client = _MockClient();
    when(() => client.getRoomById(any())).thenReturn(null);
    when(() => client.waitForRoomInSync(any(), join: true))
        .thenAnswer((_) async => SyncUpdate(nextBatch: 'x'));
  });

  /// joinRoom の呼び出しを記録する。返り値は渡されたルーム ID。
  List<({String id, List<String>? via})> recordJoins() {
    final calls = <({String id, List<String>? via})>[];
    when(() => client.joinRoom(any(), via: any(named: 'via')))
        .thenAnswer((inv) async {
          final id = inv.positionalArguments.first as String;
          calls.add((id: id, via: inv.namedArguments[#via] as List<String>?));
          return RoomId(id);
        });
    return calls;
  }

  test('未参加チャンネルへの参加時に m.space.child の via を渡す', () async {
    recordJoins();
    const ch = ChannelEntry(
      roomId: _roomId,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
      via: ['hs.example.org', 'hs.example.org'],
    );

    await joinChannel(client, ch);

    final via =
        verify(() => client.joinRoom(_roomId, via: captureAny(named: 'via')))
                .captured
                .single
            as List<String>?;
    expect(via, ['hs.example.org']);
  });

  test('via が空なら `!id:server` のドメイン部を via に使う', () async {
    recordJoins();
    const ch = ChannelEntry(
      roomId: _roomId,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
    );

    await joinChannel(client, ch);

    final via =
        verify(() => client.joinRoom(_roomId, via: captureAny(named: 'via')))
                .captured
                .single
            as List<String>?;
    expect(via, ['example.org']);
  });

  test('Room v12 形式（`:` なし）の ID では via を渡さない', () async {
    recordJoins();
    const id = '!opaqueRoomId';
    const ch = ChannelEntry(
      roomId: id,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
    );

    await joinChannel(client, ch);

    final via =
        verify(() => client.joinRoom(id, via: captureAny(named: 'via')))
                .captured
                .single
            as List<String>?;
    expect(via, isNull);
  });

  test('未参加の子スペース配下では親スペース → チャンネルの順に参加する', () async {
    final calls = recordJoins();
    const ch = ChannelEntry(
      roomId: _roomId,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
      via: ['child.example.org'],
      parentSpaceId: '!sub:example.org',
      parentSpaceJoined: false,
      parentSpaceVia: ['sub.example.org'],
    );

    await joinChannel(client, ch);

    expect(calls.map((c) => c.id), ['!sub:example.org', _roomId]);
    expect(calls.map((c) => c.via), [
      ['sub.example.org'],
      ['child.example.org'],
    ]);
  });

  test('親スペースの参加が失敗しても子チャンネルの参加は試みる', () async {
    recordJoins();
    when(() => client.joinRoom('!sub:example.org', via: any(named: 'via')))
        .thenThrow(Exception('forbidden'));
    const ch = ChannelEntry(
      roomId: _roomId,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
      via: ['child.example.org'],
      parentSpaceId: '!sub:example.org',
      parentSpaceJoined: false,
      parentSpaceVia: ['sub.example.org'],
    );

    await joinChannel(client, ch);

    verify(() => client.joinRoom(_roomId, via: any(named: 'via'))).called(1);
  });

  test('join 後にローカルで参加済みなら同期を待たずに完了する', () async {
    final room = _MockRoom();
    when(() => room.membership).thenReturn(Membership.join);
    var joined = false;
    when(() => client.getRoomById(any()))
        .thenAnswer((_) => joined ? room : null);
    when(() => client.joinRoom(any(), via: any(named: 'via')))
        .thenAnswer((inv) async {
          joined = true;
          return RoomId(inv.positionalArguments.first as String);
        });
    // 同期は永遠に来ない。参加済みならこれを待ってはいけない。
    final never = Completer<SyncUpdate>();
    when(() => client.waitForRoomInSync(any(), join: true))
        .thenAnswer((_) => never.future);
    addTearDown(() {
      if (!never.isCompleted) never.complete(SyncUpdate(nextBatch: 'x'));
    });

    const ch = ChannelEntry(
      roomId: _roomId,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
      via: ['example.org'],
    );

    await expectLater(
      joinChannel(client, ch).timeout(const Duration(seconds: 2)),
      completes,
    );
  });

  test('同期の待機登録は joinRoom より前に行われる', () async {
    final events = <String>[];
    when(() => client.waitForRoomInSync(any(), join: true)).thenAnswer((_) {
      events.add('wait');
      return Future.value(SyncUpdate(nextBatch: 'x'));
    });
    when(() => client.joinRoom(any(), via: any(named: 'via')))
        .thenAnswer((inv) async {
          events.add('join');
          return RoomId(inv.positionalArguments.first as String);
        });
    const ch = ChannelEntry(
      roomId: _roomId,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
    );

    await joinChannel(client, ch);

    // join の応答より先に sync が処理されるレースを防ぐため、
    // 待機は join の前に登録されている必要がある。
    expect(events, ['wait', 'join']);
  });

  test('同期が来なくてもタイムアウトしてハングしない', () async {
    final never = Completer<SyncUpdate>();
    when(() => client.waitForRoomInSync(any(), join: true))
        .thenAnswer((_) => never.future);
    when(() => client.joinRoom(any(), via: any(named: 'via'))).thenAnswer(
      (inv) async => RoomId(inv.positionalArguments.first as String),
    );
    addTearDown(() {
      if (!never.isCompleted) never.complete(SyncUpdate(nextBatch: 'x'));
    });

    await expectLater(
      joinRoomAndWait(
        client,
        _roomId,
        syncTimeout: const Duration(milliseconds: 20),
      ).timeout(const Duration(seconds: 2)),
      completes,
    );
  });

  test('子チャンネルの参加失敗は例外として伝播する', () async {
    when(() => client.joinRoom(_roomId, via: any(named: 'via')))
        .thenThrow(Exception('forbidden'));
    const ch = ChannelEntry(
      roomId: _roomId,
      name: 'ch',
      kind: ChannelKind.text,
      joined: false,
    );

    await expectLater(joinChannel(client, ch), throwsA(isA<Exception>()));
  });

  group('resolveJoinVia', () {
    test('via の空文字・重複を落とす', () {
      expect(
        resolveJoinVia(_roomId, const ['', 'hs.example.org', 'hs.example.org']),
        ['hs.example.org'],
      );
    });

    test('ポート付きサーバー名は : 以降をそのまま使う', () {
      expect(resolveJoinVia('!id:example.org:8448', const []), [
        'example.org:8448',
      ]);
    });

    test('ドメイン部が空・エイリアス・Room v12 形式では null', () {
      expect(resolveJoinVia('!id:', const []), isNull);
      expect(resolveJoinVia('#alias:example.org', const []), isNull);
      expect(resolveJoinVia('!opaqueRoomId', const []), isNull);
    });
  });
}
