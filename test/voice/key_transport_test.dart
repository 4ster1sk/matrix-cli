// key_transport.dart のテスト（to-device の鍵の形式とローテーション）。

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/features/voice/rtc/call_membership.dart';
import 'package:matrix_voice/features/voice/rtc/key_transport.dart';

class Sent {
  Sent(this.type, this.targets, this.content);
  final String type;
  final List<RtcKeyTarget> targets;
  final Map<String, Object?> content;
}

class FakeToDevice implements RtcToDeviceApi {
  final sent = <Sent>[];
  int failRemaining = 0;
  Completer<void>? blockNextSend;

  @override
  Future<void> sendEncryptedToDevice(
    String eventType,
    List<RtcKeyTarget> targets,
    Map<String, Object?> content,
  ) async {
    final blocker = blockNextSend;
    if (blocker != null) {
      blockNextSend = null;
      await blocker.future;
    }
    if (failRemaining > 0) {
      failRemaining--;
      throw Exception('simulated to-device failure');
    }
    sent.add(Sent(eventType, List.of(targets), content));
  }
}

const room = '!room:matrix.org';
const me = '@me:matrix.org';
const myDevice = 'MYDEV';

RtcCallMembership member(String user, String device, {int ts = 1000}) =>
    parseRtcMemberships(
      type: kCallMemberEventType,
      content: buildSessionMembershipContent(
        userId: user,
        deviceId: device,
        transports: [
          RtcTransport.livekit(livekitServiceUrl: 'https://lk.example'),
        ],
        expires: 600000,
      ),
      sender: user,
      originServerTs: ts,
    ).single;

void main() {
  group('鍵イベントの形式（ToDeviceKeyTransport）', () {
    test('従来方式の content は js-sdk の legacyContent と同じ', () {
      expect(
        buildEncryptionKeysContent(
          roomId: room,
          memberId: '$me:$myDevice',
          deviceId: myDevice,
          keyBase64: 'a2V5',
          index: 3,
        ),
        {
          'room_id': room,
          'member_id': '$me:$myDevice',
          'media_key': {'index': 3, 'key': 'a2V5'},
          'keys': {'index': 3, 'key': 'a2V5'},
          'member': {'claimed_device_id': myDevice, 'id': '$me:$myDevice'},
        },
      );
    });

    test(
      'sendKey は自分を除き、従来方式のメンバーには io.element.call.encryption_keys',
      () async {
        final api = FakeToDevice();
        final t = ToDeviceKeyTransport(
          api: api,
          roomId: room,
          userId: me,
          deviceId: myDevice,
          memberId: '$me:$myDevice',
        );
        await t.sendKey('a2V5', 0, [
          RtcKeyTarget.fromMembership(member(me, myDevice)),
          RtcKeyTarget.fromMembership(member('@bob:x', 'B')),
        ]);
        expect(api.sent.single.type, kCallEncryptionKeysEventType);
        expect(api.sent.single.targets.single.userId, '@bob:x');
      },
    );

    test('受信: 暗号化されていない鍵・別ルーム・不正な content は無視する', () async {
      final t = ToDeviceKeyTransport(
        api: FakeToDevice(),
        roomId: room,
        userId: me,
        deviceId: myDevice,
        memberId: '$me:$myDevice',
      );
      final got = <RtcReceivedKey>[];
      t.onKey.listen(got.add);
      final good = buildEncryptionKeysContent(
        roomId: room,
        memberId: '@bob:x:B',
        deviceId: 'B',
        keyBase64: 'a2V5',
        index: 1,
      );
      expect(
        t.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@bob:x',
          content: good,
          wasEncrypted: false,
        ),
        isFalse,
      );
      expect(
        t.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@bob:x',
          content: {...good, 'room_id': '!other:x'},
          wasEncrypted: true,
        ),
        isFalse,
      );
      expect(
        t.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@bob:x',
          content: {...good, 'member': <String, Object?>{}},
          wasEncrypted: true,
        ),
        isFalse,
      );
      // 自称デバイスの curve25519 鍵が実際の送信元と違う。
      expect(
        t.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@bob:x',
          content: good,
          wasEncrypted: true,
          senderCurve25519Key: 'evil',
          knownDeviceCurve25519Key: (_, _) => 'real',
        ),
        isFalse,
      );
      expect(
        t.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@bob:x',
          content: good,
          wasEncrypted: true,
        ),
        isTrue,
      );
      // 旧い形式（media_key / member_id なし、keys / member.id のみ）も受け付ける。
      expect(
        t.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@bob:x',
          content: {
            'room_id': room,
            'keys': {'index': 2, 'key': 'a2V5'},
            'member': {'claimed_device_id': 'B', 'id': 'old-id'},
          },
          wasEncrypted: true,
        ),
        isTrue,
      );
      await Future<void>.delayed(Duration.zero);
      expect(got.map((k) => k.index), [1, 2]);
      expect(got.first.memberId, '@bob:x:B');
      expect(got.last.memberId, 'old-id');
    });
  });

  group('RtcEncryptionManager', () {
    late FakeAsync fa;
    late FakeToDevice api;
    late ToDeviceKeyTransport transport;
    late List<RtcCallMembership> memberships;
    late List<RtcMediaKeyUpdate> keys;
    late RtcEncryptionManager mgr;

    void setup(FakeAsync async) {
      fa = async;
      api = FakeToDevice();
      transport = ToDeviceKeyTransport(
        api: api,
        roomId: room,
        userId: me,
        deviceId: myDevice,
        memberId: '$me:$myDevice',
        nowMs: () => fa.elapsed.inMilliseconds,
      );
      memberships = [member(me, myDevice), member('@bob:x', 'B')];
      keys = [];
      mgr = RtcEncryptionManager(
        userId: me,
        deviceId: myDevice,
        memberId: '$me:$myDevice',
        ownBackendIdentities: ['$me:$myDevice'],
        getMemberships: () => memberships,
        transport: transport,
        onMediaKey: keys.add,
        nowMs: () => fa.elapsed.inMilliseconds + 100000,
        random: Random(1),
      )..join();
    }

    test('最初の鍵（index 0）をすぐ自分に設定し、参加者に配る', () {
      fakeAsync((async) {
        setup(async);
        mgr.onMembershipsUpdate();
        // 最初の鍵は同期的に設定される（publish 前に設定するため）。
        expect(keys.single.isLocal, isTrue);
        expect(keys.single.index, 0);
        expect(keys.single.key, hasLength(32));
        expect(keys.single.backendIdentity, '$me:$myDevice');
        fa.flushMicrotasks();
        final s = api.sent.single;
        expect(s.targets.single.userId, '@bob:x');
        final mk = s.content['media_key']! as Map;
        expect(mk['index'], 0);
        expect(base64.decode(mk['key']! as String), keys.single.key);
      });
    });

    test('退出者がいたら新しい鍵（index+1）を全員に配り、1 秒後に使い始める', () {
      fakeAsync((async) {
        setup(async);
        memberships.add(member('@carol:x', 'C'));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent.single.targets, hasLength(2));
        memberships.removeWhere((m) => m.userId == '@carol:x');
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, hasLength(2));
        expect((api.sent[1].content['media_key']! as Map)['index'], 1);
        expect(api.sent[1].targets.single.userId, '@bob:x');
        expect(keys.where((k) => k.isLocal), hasLength(1));
        fa.elapse(const Duration(milliseconds: 1000));
        final local = keys.where((k) => k.isLocal).toList();
        expect(local, hasLength(2));
        expect(local.last.index, 1);
      });
    });

    test('鍵が新しいうちの新規参加者には同じ鍵を配る', () {
      fakeAsync((async) {
        setup(async);
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        memberships.add(member('@dave:x', 'D'));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, hasLength(2));
        expect((api.sent[1].content['media_key']! as Map)['index'], 0);
        expect(api.sent[1].targets.single.userId, '@dave:x');
      });
    });

    test('鍵が古ければ新規参加者でもローテーションする', () {
      fakeAsync((async) {
        setup(async);
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        fa.elapse(const Duration(seconds: 11));
        memberships.add(member('@dave:x', 'D'));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect((api.sent[1].content['media_key']! as Map)['index'], 1);
        expect(api.sent[1].targets, hasLength(2));
      });
    });

    test('受信した鍵は LiveKit の参加者 ID（legacy とハッシュ化の両方）に設定する', () {
      fakeAsync((async) {
        setup(async);
        final key = List<int>.generate(32, (i) => i);
        transport.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@bob:x',
          content: buildEncryptionKeysContent(
            roomId: room,
            memberId: '@bob:x:B',
            deviceId: 'B',
            keyBase64: base64.encode(key),
            index: 5,
          ),
          wasEncrypted: true,
        );
        fa.flushMicrotasks();
        final remotes = keys.where((k) => !k.isLocal).toList();
        expect(
          remotes.map((k) => k.backendIdentity),
          [
            '@bob:x:B',
            computeHashedBackendIdentity('@bob:x', '@bob:x:B'),
          ],
        );
        for (final remote in remotes) {
          expect(remote.index, 5);
          expect(remote.key, key);
        }
      });
    });

    test('メンバーシップより先に届いた鍵は、届いてから設定する', () {
      fakeAsync((async) {
        setup(async);
        transport.handleToDeviceEvent(
          type: kCallEncryptionKeysEventType,
          sender: '@erin:x',
          content: buildEncryptionKeysContent(
            roomId: room,
            memberId: '@erin:x:E',
            deviceId: 'E',
            keyBase64: base64.encode(List<int>.filled(32, 7)),
            index: 0,
          ),
          wasEncrypted: true,
        );
        fa.flushMicrotasks();
        expect(keys.where((k) => !k.isLocal), isEmpty);
        memberships.add(member('@erin:x', 'E'));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(
          keys.where((k) => !k.isLocal).map((k) => k.backendIdentity),
          [
            '@erin:x:E',
            computeHashedBackendIdentity('@erin:x', '@erin:x:E'),
          ],
        );
      });
    });
    test('新規参加によるローテーションの sendKey 失敗後、10 秒以内の再配布でも新しい送信鍵が有効化される', () {
      fakeAsync((async) {
        setup(async);
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(mgr.currentKeyIndex, 0);
        expect(keys.where((k) => k.isLocal).map((k) => k.index), [0]);

        // 10 秒経過後に新規参加 → sendKey を 1 回失敗させる（keyId 1 を消費して失敗）
        fa.elapse(const Duration(seconds: 11));
        memberships.add(member('@dave:x', 'D'));
        api.failRemaining = 1;
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();

        // 失敗時は _outbound が進まず、送信鍵は index 0 のまま
        expect(mgr.currentKeyIndex, 0);
        expect(api.sent, hasLength(1));
        expect(keys.where((k) => k.isLocal).map((k) => k.index), [0]);

        // 10 秒以内（1 秒後）に再配布して成功する（部分失敗時の衝突防止で新 keyId 2 が使われる）
        fa.elapse(const Duration(seconds: 1));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();

        expect(api.sent, hasLength(2));
        final mk = api.sent[1].content['media_key']! as Map;
        expect(mk['index'], 2);
        expect(
          api.sent[1].targets.map((t) => t.userId),
          unorderedEquals(['@bob:x', '@dave:x']),
        );
        // useKeyDelayMs 待機中は currentKeyIndex も旧鍵 (0) のまま
        expect(mgr.currentKeyIndex, 0);

        // useKeyDelayMs 後に currentKeyIndex とローカル送信鍵が同時に index 2 へ切り替わる
        fa.elapse(const Duration(milliseconds: 1000));
        expect(mgr.currentKeyIndex, 2);
        final locals = keys.where((k) => k.isLocal).toList();
        expect(locals.map((k) => k.index), [0, 2]);
        expect(locals.last.key, base64.decode(mk['key']! as String));
      });
    });

    test('退出によるローテーションの sendKey 失敗後、10 秒以内の再配布でも新しい送信鍵が有効化される', () {
      fakeAsync((async) {
        setup(async);
        memberships.add(member('@carol:x', 'C'));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(mgr.currentKeyIndex, 0);

        // 退出直後のローテーション配布が 2 回連続で失敗する
        memberships.removeWhere((m) => m.userId == '@carol:x');
        api.failRemaining = 2;
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(mgr.currentKeyIndex, 0);
        expect(api.sent, hasLength(1));

        fa.elapse(const Duration(seconds: 1));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(mgr.currentKeyIndex, 0);
        expect(api.sent, hasLength(1));

        // 3 回目で成功する
        fa.elapse(const Duration(seconds: 1));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, hasLength(2));
        final mk = api.sent[1].content['media_key']! as Map;
        expect(mk['index'], 3);
        expect(api.sent[1].targets.single.userId, '@bob:x');
        expect(mgr.currentKeyIndex, 0);

        fa.elapse(const Duration(milliseconds: 1000));
        expect(mgr.currentKeyIndex, 3);
        final locals = keys.where((k) => k.isLocal).toList();
        expect(locals.map((k) => k.index), [0, 3]);
        expect(locals.last.key, base64.decode(mk['key']! as String));
      });
    });

    test('初回鍵 (index 0) の sendKey 失敗後、10 秒以内は index 0 をそのまま配り、10 秒経過後はローテーションする',
        () {
      fakeAsync((async) {
        setup(async);
        api.failRemaining = 1;
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, isEmpty);
        expect(keys.where((k) => k.isLocal).map((k) => k.index), [0]);

        fa.elapse(const Duration(seconds: 1));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        fa.elapse(const Duration(milliseconds: 1000));

        expect(api.sent, hasLength(1));
        expect((api.sent.single.content['media_key']! as Map)['index'], 0);
        expect(keys.where((k) => k.isLocal).map((k) => k.index), [0]);
      });

      fakeAsync((async) {
        setup(async);
        api.failRemaining = 1;
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, isEmpty);

        // 10 秒経過後の再配布では index 1 へローテーションされる
        fa.elapse(const Duration(seconds: 11));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        fa.elapse(const Duration(milliseconds: 1000));

        expect(api.sent, hasLength(1));
        expect((api.sent.single.content['media_key']! as Map)['index'], 1);
        expect(mgr.currentKeyIndex, 1);
        expect(keys.where((k) => k.isLocal).map((k) => k.index), [0, 1]);
      });
    });

    test('sendKey 待機中および useKeyDelayMs 待機中に leave() されると送信鍵を進めず _emitOwn しない', () {
      fakeAsync((async) {
        setup(async);
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();

        // useKeyDelayMs 待機中に leave()
        fa.elapse(const Duration(seconds: 11));
        memberships.add(member('@dave:x', 'D'));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, hasLength(2));
        expect(mgr.currentKeyIndex, 0);

        unawaited(mgr.leave());
        fa.elapse(const Duration(milliseconds: 1000));
        expect(mgr.currentKeyIndex, isNull);
        expect(keys.where((k) => k.isLocal).map((k) => k.index), [0]);
      });

      fakeAsync((async) {
        setup(async);
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();

        // sendKey 待機中に leave()
        final blocker = Completer<void>();
        api.blockNextSend = blocker;
        fa.elapse(const Duration(seconds: 11));
        memberships.add(member('@dave:x', 'D'));
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();

        unawaited(mgr.leave());
        blocker.complete();
        fa.elapse(const Duration(milliseconds: 1000));
        expect(mgr.currentKeyIndex, isNull);
        expect(keys.where((k) => k.isLocal).map((k) => k.index), [0]);
      });
    });

    test('同一デバイスが 10 秒以内に新しい membershipTs で再参加しても sharedWith が重複せず再配布される', () {
      fakeAsync((async) {
        setup(async);
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, hasLength(1));

        // 同じデバイスが新しい membershipTs で再参加
        memberships = [member(me, myDevice), member('@bob:x', 'B', ts: 2000)];
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, hasLength(2));
        expect((api.sent[1].content['media_key']! as Map)['index'], 0);
        expect(api.sent[1].targets.single.userId, '@bob:x');

        // 変化なしなら再配布しない
        mgr.onMembershipsUpdate();
        fa.flushMicrotasks();
        expect(api.sent, hasLength(2));
      });
    });
  });

  test('base64 はパディングなし・URL セーフでも読める', () {
    expect(decodeKeyBase64('a2V5'), utf8.encode('key'));
    expect(decodeKeyBase64('a2V5cw'), utf8.encode('keys'));
    expect(decodeKeyBase64('-_8'), [0xfb, 0xff]);
  });
}
