// スペース・ルームへのユーザー招待に関する純粋なロジック。

import 'package:matrix/matrix.dart';

import '../../l10n/generated/app_localizations.dart';

/// ユーザー招待の失敗理由。
enum InviteFailure {
  invalidUserId,
  self,
  alreadyJoined,
  alreadyInvited,
  banned,
  noPermission,
  forbidden,
  blocked,
  rateLimited,
  unsupportedRoomVersion,
  unknown,
}

/// 招待対象ユーザーの現在のメンバーシップ状態。
enum InviteTargetState { none, joined, invited, banned }

final _whitespacePattern = RegExp(r'\s');

/// 入力文字列から招待対象の Matrix ユーザー ID を解析する。
UserId? parseInviteUserId(String raw) {
  final trimmed = raw.trim();
  if (!trimmed.startsWith('@')) return null;
  if (_whitespacePattern.hasMatch(trimmed)) return null;
  final colon = trimmed.indexOf(':');
  if (colon <= 1 || colon == trimmed.length - 1) return null;
  if (!trimmed.isValidMatrixIdStrict(strictDomainCheck: true)) return null;
  return UserId(trimmed);
}

/// 自分がこのルームにユーザーを招待できる権限を持つか。
bool canInviteToRoom(Room room) {
  if (room.membership != Membership.join) return false;
  final content = room.getState(EventTypes.RoomPowerLevels)?.content;
  final rawInvite = content?['invite'];
  final required = rawInvite is int ? rawInvite : 0;
  return room.ownPowerLevel.level >= required;
}

/// 招待対象ユーザーの現在のメンバーシップ状態を返す。
InviteTargetState inviteTargetState(Room room, UserId target) {
  final membership = room
      .getState(EventTypes.RoomMember, target)
      ?.content['membership'];
  return switch (membership) {
    'join' => InviteTargetState.joined,
    'invite' => InviteTargetState.invited,
    'ban' => InviteTargetState.banned,
    _ => InviteTargetState.none,
  };
}

/// 招待リクエスト前に分かる失敗理由を返す。問題なければ null。
InviteFailure? precheckInvite(Room room, UserId target, UserId self) {
  if (target == self) return InviteFailure.self;
  switch (inviteTargetState(room, target)) {
    case InviteTargetState.joined:
      return InviteFailure.alreadyJoined;
    case InviteTargetState.invited:
      return InviteFailure.alreadyInvited;
    case InviteTargetState.banned:
      return InviteFailure.banned;
    case InviteTargetState.none:
      break;
  }
  if (!canInviteToRoom(room)) return InviteFailure.noPermission;
  return null;
}

/// 招待 API の例外をユーザー向けの失敗理由へ変換する。
InviteFailure mapInviteFailure(Object error) {
  if (error is! MatrixException) return InviteFailure.unknown;
  return switch (error.errcode) {
    'M_INVALID_USERNAME' => InviteFailure.invalidUserId,
    'M_FORBIDDEN' => InviteFailure.forbidden,
    'M_INVITE_BLOCKED' => InviteFailure.blocked,
    'M_LIMIT_EXCEEDED' => InviteFailure.rateLimited,
    'M_UNSUPPORTED_ROOM_VERSION' => InviteFailure.unsupportedRoomVersion,
    _ => InviteFailure.unknown,
  };
}

/// ユーザー検索 API の例外が「検索機能を利用できない」ことを示すか。
///
/// SDK の `unexpectedResponse` は `response` を設定しないため、
/// HTTP ステータスではなく errcode で判定する。
bool isUserSearchUnavailable(MatrixException error) {
  return switch (error.errcode) {
    'M_UNRECOGNIZED' || 'M_NOT_FOUND' || 'M_FORBIDDEN' => true,
    _ => false,
  };
}

/// 失敗理由を表示用の文言へ変換する。
String formatInviteFailure(
  AppLocalizations l10n,
  InviteFailure failure, {
  String? detail,
}) {
  final trimmedDetail = detail?.trim();
  if (failure == InviteFailure.unknown &&
      trimmedDetail != null &&
      trimmedDetail.isNotEmpty) {
    return l10n.inviteFailureUnknownDetail(trimmedDetail);
  }
  return switch (failure) {
    InviteFailure.invalidUserId => l10n.inviteFailureInvalidUserId,
    InviteFailure.self => l10n.inviteFailureSelf,
    InviteFailure.alreadyJoined => l10n.inviteFailureAlreadyJoined,
    InviteFailure.alreadyInvited => l10n.inviteFailureAlreadyInvited,
    InviteFailure.banned => l10n.inviteFailureBanned,
    InviteFailure.noPermission => l10n.inviteFailureNoPermission,
    InviteFailure.forbidden => l10n.inviteFailureForbidden,
    InviteFailure.blocked => l10n.inviteFailureBlocked,
    InviteFailure.rateLimited => l10n.inviteFailureRateLimited,
    InviteFailure.unsupportedRoomVersion =>
      l10n.inviteFailureUnsupportedRoomVersion,
    InviteFailure.unknown => l10n.inviteFailureUnknown,
  };
}
