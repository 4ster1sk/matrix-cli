// スペース・ルームへのユーザー招待ロジックの単体テスト。

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/features/spaces/invite_actions.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';

class _MockRoom extends Mock implements Room {}

const _self = UserId('@me:example.org');
const _target = UserId('@alice:example.org');

StrippedStateEvent _stateEvent(String type, Map<String, Object?> content) =>
    StrippedStateEvent(
      type: type,
      content: content,
      senderId: const UserId('@admin:example.org'),
    );

StrippedStateEvent _powerLevels(Map<String, Object?> content) =>
    _stateEvent(EventTypes.RoomPowerLevels, content);

StrippedStateEvent _member(String membership) =>
    _stateEvent(EventTypes.RoomMember, {'membership': membership});

_MockRoom _room({
  Membership membership = Membership.join,
  PowerLevel? ownPowerLevel,
  StrippedStateEvent? powerLevels,
  Map<UserId, StrippedStateEvent> members = const {},
}) {
  final room = _MockRoom();
  when(() => room.membership).thenReturn(membership);
  when(() => room.ownPowerLevel).thenReturn(ownPowerLevel ?? PowerLevel.admin);
  when(() => room.getState(EventTypes.RoomPowerLevels)).thenReturn(powerLevels);
  when(() => room.getState(EventTypes.RoomMember, any())).thenReturn(null);
  for (final entry in members.entries) {
    when(() => room.getState(EventTypes.RoomMember, entry.key))
        .thenReturn(entry.value);
  }
  return room;
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));

  group('parseInviteUserId', () {
    test('前後の空白を除いた有効なユーザー ID を返す', () {
      expect(
        parseInviteUserId('  @alice:example.org  '),
        const UserId('@alice:example.org'),
      );
    });

    test('@ で始まらない・形式不正な入力は null', () {
      expect(parseInviteUserId(''), isNull);
      expect(parseInviteUserId('alice'), isNull);
      expect(parseInviteUserId('@alice'), isNull);
      expect(parseInviteUserId('@alice:'), isNull);
      expect(parseInviteUserId('#room:example.org'), isNull);
      expect(parseInviteUserId('!room:example.org'), isNull);
    });

    test('ローカルパートが空・空白を含む・ドメインが不正な入力は null', () {
      expect(parseInviteUserId('@:example.org'), isNull);
      expect(parseInviteUserId('@alice:foo bar'), isNull);
      expect(parseInviteUserId('@alice:exa mple.org'), isNull);
      expect(parseInviteUserId('@ali ce:example.org'), isNull);
      expect(parseInviteUserId('@alice:exa_mple.org'), isNull);
    });
  });

  group('canInviteToRoom', () {
    test('power_levels がなければ invite は既定の 0 で通常メンバーも招待できる', () {
      final room = _room(ownPowerLevel: PowerLevel.user);
      expect(canInviteToRoom(room), isTrue);
    });

    test('invite が 50 なら通常メンバーは招待できずモデレーター以上はできる', () {
      final powerLevels = _powerLevels({'invite': 50});
      expect(
        canInviteToRoom(
          _room(ownPowerLevel: PowerLevel.user, powerLevels: powerLevels),
        ),
        isFalse,
      );
      expect(
        canInviteToRoom(
          _room(ownPowerLevel: PowerLevel.moderator, powerLevels: powerLevels),
        ),
        isTrue,
      );
      expect(
        canInviteToRoom(
          _room(ownPowerLevel: PowerLevel.admin, powerLevels: powerLevels),
        ),
        isTrue,
      );
    });

    test('invite が整数でなければ既定の 0 として扱う', () {
      final room = _room(
        ownPowerLevel: PowerLevel.user,
        powerLevels: _powerLevels({'invite': '50'}),
      );
      expect(canInviteToRoom(room), isTrue);
    });

    test('参加していないルームでは招待できない', () {
      final room = _room(
        membership: Membership.invite,
        ownPowerLevel: PowerLevel.owner,
      );
      expect(canInviteToRoom(room), isFalse);
    });
  });

  group('inviteTargetState / precheckInvite', () {
    test('対象のメンバーシップ状態を返す', () {
      final room = _room(
        members: {
          const UserId('@joined:example.org'): _member('join'),
          const UserId('@invited:example.org'): _member('invite'),
          const UserId('@banned:example.org'): _member('ban'),
          const UserId('@left:example.org'): _member('leave'),
        },
      );
      expect(
        inviteTargetState(room, const UserId('@joined:example.org')),
        InviteTargetState.joined,
      );
      expect(
        inviteTargetState(room, const UserId('@invited:example.org')),
        InviteTargetState.invited,
      );
      expect(
        inviteTargetState(room, const UserId('@banned:example.org')),
        InviteTargetState.banned,
      );
      expect(
        inviteTargetState(room, const UserId('@left:example.org')),
        InviteTargetState.none,
      );
      expect(
        inviteTargetState(room, const UserId('@unknown:example.org')),
        InviteTargetState.none,
      );
    });

    test('自分自身・参加済み・招待済み・禁止済みを事前に弾く', () {
      final room = _room(
        members: {
          const UserId('@joined:example.org'): _member('join'),
          const UserId('@invited:example.org'): _member('invite'),
          const UserId('@banned:example.org'): _member('ban'),
        },
      );
      expect(precheckInvite(room, _self, _self), InviteFailure.self);
      expect(
        precheckInvite(room, const UserId('@joined:example.org'), _self),
        InviteFailure.alreadyJoined,
      );
      expect(
        precheckInvite(room, const UserId('@invited:example.org'), _self),
        InviteFailure.alreadyInvited,
      );
      expect(
        precheckInvite(room, const UserId('@banned:example.org'), _self),
        InviteFailure.banned,
      );
      expect(precheckInvite(room, _target, _self), isNull);
    });

    test('招待権限がなければ noPermission', () {
      final room = _room(
        ownPowerLevel: PowerLevel.user,
        powerLevels: _powerLevels({'invite': 50}),
      );
      expect(precheckInvite(room, _target, _self), InviteFailure.noPermission);
    });
  });

  group('mapInviteFailure', () {
    MatrixException error(String errcode) =>
        MatrixException.fromJson({'errcode': errcode, 'error': 'detail'});

    test('MatrixException の errcode を対応する失敗理由へ変換する', () {
      expect(
        mapInviteFailure(error('M_INVALID_USERNAME')),
        InviteFailure.invalidUserId,
      );
      expect(mapInviteFailure(error('M_FORBIDDEN')), InviteFailure.forbidden);
      expect(
        mapInviteFailure(error('M_INVITE_BLOCKED')),
        InviteFailure.blocked,
      );
      expect(
        mapInviteFailure(error('M_LIMIT_EXCEEDED')),
        InviteFailure.rateLimited,
      );
      expect(
        mapInviteFailure(error('M_UNSUPPORTED_ROOM_VERSION')),
        InviteFailure.unsupportedRoomVersion,
      );
      expect(mapInviteFailure(error('M_UNKNOWN')), InviteFailure.unknown);
    });

    test('MatrixException 以外は unknown', () {
      expect(mapInviteFailure(Exception('boom')), InviteFailure.unknown);
    });
  });

  group('isUserSearchUnavailable', () {
    MatrixException error(String errcode) =>
        MatrixException.fromJson({'errcode': errcode, 'error': 'detail'});

    test('response がなくても errcode で検索利用不可を判定する', () {
      expect(isUserSearchUnavailable(error('M_UNRECOGNIZED')), isTrue);
      expect(isUserSearchUnavailable(error('M_NOT_FOUND')), isTrue);
      expect(isUserSearchUnavailable(error('M_FORBIDDEN')), isTrue);
    });

    test('レート制限やその他のエラーは検索利用不可ではない', () {
      expect(isUserSearchUnavailable(error('M_LIMIT_EXCEEDED')), isFalse);
      expect(isUserSearchUnavailable(error('M_UNKNOWN')), isFalse);
    });
  });

  group('inviteTargetActionState', () {
    test('招待中・招待済み・参加済み・禁止・招待可能を優先順位付きで解決する', () {
      expect(
        inviteTargetActionState(
          inviting: true,
          invited: true,
          targetState: InviteTargetState.joined,
        ),
        InviteTargetActionState.inviting,
      );
      expect(
        inviteTargetActionState(
          inviting: false,
          invited: true,
          targetState: InviteTargetState.joined,
        ),
        InviteTargetActionState.invited,
      );
      expect(
        inviteTargetActionState(
          inviting: false,
          invited: false,
          targetState: InviteTargetState.invited,
        ),
        InviteTargetActionState.invited,
      );
      expect(
        inviteTargetActionState(
          inviting: false,
          invited: false,
          targetState: InviteTargetState.joined,
        ),
        InviteTargetActionState.joined,
      );
      expect(
        inviteTargetActionState(
          inviting: false,
          invited: false,
          targetState: InviteTargetState.banned,
        ),
        InviteTargetActionState.banned,
      );
      expect(
        inviteTargetActionState(
          inviting: false,
          invited: false,
          targetState: InviteTargetState.none,
        ),
        InviteTargetActionState.actionable,
      );
    });

    test('招待中・招待可能以外は表示文言を返す', () {
      expect(
        inviteTargetActionLabel(l10n, InviteTargetActionState.inviting),
        isNull,
      );
      expect(
        inviteTargetActionLabel(l10n, InviteTargetActionState.actionable),
        isNull,
      );
      expect(
        inviteTargetActionLabel(l10n, InviteTargetActionState.invited),
        l10n.inviteUserInvited,
      );
      expect(
        inviteTargetActionLabel(l10n, InviteTargetActionState.joined),
        l10n.inviteUserJoined,
      );
      expect(
        inviteTargetActionLabel(l10n, InviteTargetActionState.banned),
        l10n.inviteUserBanned,
      );
    });
  });

  group('formatInviteFailure', () {
    test('すべての失敗理由で空でない文言を返す', () {
      for (final failure in InviteFailure.values) {
        expect(formatInviteFailure(l10n, failure), isNotEmpty);
      }
    });

    test('unknown は詳細があれば文言に含める', () {
      expect(
        formatInviteFailure(l10n, InviteFailure.unknown, detail: 'server says'),
        contains('server says'),
      );
    });
  });
}
