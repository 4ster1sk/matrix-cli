// メンバー一覧・ユーザー情報で共通のロール区分と表示ラベル。

import 'package:matrix/matrix.dart';

import '../../l10n/generated/app_localizations.dart';

/// メンバー一覧でのロール区分。
///
/// チャット側の権限タグ（`powerTagOf`）と基準を揃え、
/// Room v12+ の作成者（[PowerLevel.owner]）も [admin] にまとめる。
enum MemberRoleGroup { admin, moderator, member }

/// 権限レベルからメンバー一覧のロール区分を返す。
MemberRoleGroup memberRoleGroupOf(PowerLevel powerLevel) {
  if (powerLevel.level >= PowerLevel.defaultAdminLevel) {
    return MemberRoleGroup.admin;
  }
  if (powerLevel.level >= PowerLevel.defaultModeratorLevel) {
    return MemberRoleGroup.moderator;
  }
  return MemberRoleGroup.member;
}

/// ロール区分に対応するローカライズ済みラベルを返す。
String memberRoleLabel(AppLocalizations l10n, MemberRoleGroup role) =>
    switch (role) {
      MemberRoleGroup.admin => l10n.shellUserInfoRoleAdmin,
      MemberRoleGroup.moderator => l10n.shellUserInfoRoleModerator,
      MemberRoleGroup.member => l10n.shellUserInfoRoleMember,
    };
