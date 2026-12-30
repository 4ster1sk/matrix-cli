// ユーザー招待ダイアログの UI 状態。

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:matrix/matrix.dart';

import 'invite_actions.dart';

part 'invite_dialog_state.freezed.dart';

/// ユーザー検索の状態。
@freezed
sealed class InviteSearchState with _$InviteSearchState {
  /// 検索していない。
  const factory InviteSearchState.idle() = InviteSearchIdle;

  /// 検索中。
  const factory InviteSearchState.loading() = InviteSearchLoading;

  /// 検索結果あり。
  const factory InviteSearchState.results(
    List<Profile> results, {
    required bool limited,
  }) = InviteSearchResults;

  /// サーバーでユーザー検索が利用できない。
  const factory InviteSearchState.unavailable() = InviteSearchUnavailable;

  /// 検索に失敗した。
  const factory InviteSearchState.failed(InviteFailure failure) =
      InviteSearchFailed;
}

/// ユーザー招待ダイアログの状態。
@freezed
class InviteDialogState with _$InviteDialogState {
  const InviteDialogState({
    required this.search,
    this.query = '',
    this.inviting = const <String>{},
    this.invited = const <String>{},
    this.inputFailure,
    this.inputFailureDetail,
    this.manualFailuresByUserId = const <String, InviteFailure>{},
    this.manualFailureDetailsByUserId = const <String, String>{},
    this.failuresByUserId = const <String, InviteFailure>{},
    this.failureDetailsByUserId = const <String, String>{},
  });

  /// 入力欄の現在の文字列。
  final String query;

  /// ユーザー検索の状態。
  final InviteSearchState search;

  /// 招待リクエスト送信中のユーザー ID。
  final Set<String> inviting;

  /// このダイアログから招待に成功したユーザー ID。
  final Set<String> invited;

  /// ユーザー ID として解釈できない手入力の失敗理由。
  final InviteFailure? inputFailure;

  /// ユーザー ID として解釈できない手入力の失敗詳細。
  final String? inputFailureDetail;

  /// 手入力からの招待失敗理由（ユーザー ID ごと）。
  final Map<String, InviteFailure> manualFailuresByUserId;

  /// 手入力からの招待失敗の詳細（ユーザー ID ごと）。
  final Map<String, String> manualFailureDetailsByUserId;

  /// 検索結果の候補行に表示する、ユーザー ID ごとの招待失敗理由。
  final Map<String, InviteFailure> failuresByUserId;

  /// 検索結果の候補行に表示する、ユーザー ID ごとの招待失敗の詳細。
  final Map<String, String> failureDetailsByUserId;
}
