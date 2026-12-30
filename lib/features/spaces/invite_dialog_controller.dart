// ユーザー招待ダイアログの状態管理。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/matrix.dart';

import '../../core/client_manager.dart';
import '../../core/logging.dart';
import 'invite_actions.dart';
import 'invite_dialog_state.dart';

export 'invite_dialog_state.dart';

/// ユーザー検索を開始するまでのデバウンス時間（テストで上書き可能）。
final inviteSearchDebounceProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 300),
);

class InviteDialogController extends Notifier<InviteDialogState> {
  InviteDialogController(this.roomId);

  final String roomId;

  Timer? _debounce;

  /// 古い検索結果が新しい検索結果を上書きしないための世代番号。
  int _generation = 0;

  @override
  InviteDialogState build() {
    ref.onDispose(() {
      _debounce?.cancel();
      _debounce = null;
      _generation++;
    });
    return const InviteDialogState(search: InviteSearchState.idle());
  }

  /// 検索語を更新し、必要ならデバウンス後にユーザー検索を実行する。
  void setQuery(String raw) {
    _debounce?.cancel();
    _debounce = null;
    final term = raw.trim();
    final generation = ++_generation;
    if (term.length < 2) {
      state = state.copyWith(
        query: raw,
        search: const InviteSearchState.idle(),
        inputFailure: null,
        inputFailureDetail: null,
      );
      return;
    }
    state = state.copyWith(
      query: raw,
      search: const InviteSearchState.loading(),
      inputFailure: null,
      inputFailureDetail: null,
    );
    _debounce = Timer(ref.read(inviteSearchDebounceProvider), () {
      unawaited(_search(term, generation));
    });
  }

  Future<void> _search(String term, int generation) async {
    final client = ref.read(clientProvider);
    try {
      final response = await client.searchUserDirectory(term, limit: 20);
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(
        search: InviteSearchState.results(
          response.results,
          limited: response.limited,
        ),
      );
    } on MatrixException catch (e, s) {
      if (!ref.mounted || generation != _generation) return;
      if (isUserSearchUnavailable(e)) {
        state = state.copyWith(search: const InviteSearchState.unavailable());
        return;
      }
      log('spaces').warning('ユーザー検索に失敗しました', e, s);
      state = state.copyWith(
        search: InviteSearchState.failed(mapInviteFailure(e)),
      );
    } on Object catch (e, s) {
      if (!ref.mounted || generation != _generation) return;
      log('spaces').warning('ユーザー検索に失敗しました', e, s);
      state = state.copyWith(
        search: const InviteSearchState.failed(InviteFailure.unknown),
      );
    }
  }

  /// ユーザーをルームへ招待する。検索が使えなくても手入力で招待できる。
  ///
  /// [fromCandidate] が true の場合は検索結果の行に紐づく失敗として保持し、
  /// 手入力欄の失敗表示とは分離する。
  Future<void> invite(String rawUserId, {bool fromCandidate = false}) async {
    final target = parseInviteUserId(rawUserId);
    if (target == null) {
      if (fromCandidate) return;
      state = state.copyWith(
        inputFailure: InviteFailure.invalidUserId,
        inputFailureDetail: null,
      );
      return;
    }
    final targetId = target.toString();
    if (state.invited.contains(targetId)) {
      if (fromCandidate) return;
      _recordFailure(
        targetId,
        InviteFailure.alreadyInvited,
        null,
        fromCandidate: false,
      );
      return;
    }
    if (state.inviting.contains(targetId)) return;

    // 同じユーザーを再試行するときは、そのユーザーの手入力・候補行の
    // エラーだけを消す。他のユーザーのエラーは保持する。
    _clearFailures(targetId);

    final client = ref.read(clientProvider);
    final room = client.getRoomById(RoomId(roomId));
    if (room == null) {
      _recordFailure(
        targetId,
        InviteFailure.unknown,
        null,
        fromCandidate: fromCandidate,
      );
      return;
    }
    final self = client.userID;
    if (self == null) {
      _recordFailure(
        targetId,
        InviteFailure.noPermission,
        null,
        fromCandidate: fromCandidate,
      );
      return;
    }
    final precheck = precheckInvite(room, target, self);
    if (precheck != null) {
      _recordFailure(targetId, precheck, null, fromCandidate: fromCandidate);
      return;
    }

    state = state.copyWith(inviting: {...state.inviting, targetId});
    try {
      await client.inviteUser(room.id, target);
      if (!ref.mounted) return;
      state = state.copyWith(
        inviting: {...state.inviting}..remove(targetId),
        invited: {...state.invited, targetId},
        failuresByUserId: {...state.failuresByUserId}..remove(targetId),
        failureDetailsByUserId: {...state.failureDetailsByUserId}
          ..remove(targetId),
        manualFailuresByUserId: {...state.manualFailuresByUserId}
          ..remove(targetId),
        manualFailureDetailsByUserId: {...state.manualFailureDetailsByUserId}
          ..remove(targetId),
      );
    } on Object catch (e, s) {
      if (!ref.mounted) return;
      log('spaces').warning('ユーザー $targetId をルーム $roomId に招待できませんでした', e, s);
      state = state.copyWith(inviting: {...state.inviting}..remove(targetId));
      final failure = mapInviteFailure(e);
      final detail = e is MatrixException ? e.errorMessage : '$e';
      _recordFailure(targetId, failure, detail, fromCandidate: fromCandidate);
    }
  }

  /// 対象ユーザー ID に紐づく手入力・候補行のエラーを消す。
  void _clearFailures(String targetId) {
    final hasFailure =
        state.failuresByUserId.containsKey(targetId) ||
        state.failureDetailsByUserId.containsKey(targetId) ||
        state.manualFailuresByUserId.containsKey(targetId) ||
        state.manualFailureDetailsByUserId.containsKey(targetId);
    if (!hasFailure) return;
    state = state.copyWith(
      failuresByUserId: {...state.failuresByUserId}..remove(targetId),
      failureDetailsByUserId: {...state.failureDetailsByUserId}
        ..remove(targetId),
      manualFailuresByUserId: {...state.manualFailuresByUserId}
        ..remove(targetId),
      manualFailureDetailsByUserId: {...state.manualFailureDetailsByUserId}
        ..remove(targetId),
    );
  }

  void _recordFailure(
    String targetId,
    InviteFailure failure,
    String? detail, {
    required bool fromCandidate,
  }) {
    if (fromCandidate) {
      final details = {...state.failureDetailsByUserId};
      if (detail != null && detail.trim().isNotEmpty) {
        details[targetId] = detail;
      } else {
        details.remove(targetId);
      }
      state = state.copyWith(
        failuresByUserId: {...state.failuresByUserId, targetId: failure},
        failureDetailsByUserId: details,
      );
      return;
    }
    final details = {...state.manualFailureDetailsByUserId};
    if (detail != null && detail.trim().isNotEmpty) {
      details[targetId] = detail;
    } else {
      details.remove(targetId);
    }
    state = state.copyWith(
      manualFailuresByUserId: {
        ...state.manualFailuresByUserId,
        targetId: failure,
      },
      manualFailureDetailsByUserId: details,
    );
  }
}

final inviteDialogControllerProvider = NotifierProvider.autoDispose
    .family<InviteDialogController, InviteDialogState, String>(
      InviteDialogController.new,
    );
