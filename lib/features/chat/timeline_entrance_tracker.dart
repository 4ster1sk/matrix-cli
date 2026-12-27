// タイムライン行の安定キー解決と新規出現アニメーション対象判定（純粋 Dart）。

import 'package:matrix/matrix.dart';

import 'message_grouping.dart';

/// [TimelineEntranceTracker.reconcile] の結果。
class TimelineEntranceSnapshot {
  const TimelineEntranceSnapshot({
    required this.rowKeys,
    required this.keyToIndex,
  });

  /// `reversedRows` の各行に対応する安定キー（同じインデックス）。
  final List<String> rowKeys;

  /// 安定キー → `reversedRows` 内のインデックス（`findChildIndexCallback` 用）。
  final Map<String, int> keyToIndex;
}

/// タイムラインの行ごとの安定キーを管理し、新規到着した行だけを
/// 出現アニメーション対象として追跡する。
class TimelineEntranceTracker {
  TimelineEntranceTracker({this.maxAnimatedBatch = defaultMaxAnimatedBatch});

  static const int defaultMaxAnimatedBatch = 5;

  /// 1 回の更新でアニメーションさせる新規メッセージ行の上限。
  final int maxAnimatedBatch;

  bool _initialized = false;
  final Set<String> _knownKeys = <String>{};
  final Set<String> _activeAnimations = <String>{};
  final Map<String, String> _eventIdToKey = <String, String>{};
  final Map<String, String> _txIdToKey = <String, String>{};

  /// 行の安定キーを解決する。
  ///
  /// [MessageRow] は `eventId` と非空 `transactionId` の双方向マッピングにより、
  /// ローカルエコー → サーバー確定 → 後続同期（`transactionId == null`）の
  /// 全遷移で同一キーを返す。
  String resolveKey(TimelineRow<Event> row) {
    switch (row) {
      case DateSeparatorRow(:final date):
        return 'date:${date.year}-${date.month}-${date.day}';
      case MessageRow(:final item):
        final event = item.value;
        final eventId = event.eventId;
        final rawTxId = event.transactionId;
        final txId = rawTxId != null && rawTxId.isNotEmpty ? rawTxId : null;

        final existing =
            _eventIdToKey[eventId] ?? (txId != null ? _txIdToKey[txId] : null);
        final key = existing ?? 'msg:$eventId';
        _eventIdToKey[eventId] = key;
        if (txId != null) {
          _txIdToKey[txId] = key;
        }
        return key;
    }
  }

  /// 新しいスナップショットを反映し、安定キー一覧とインデックスマップを返す。
  TimelineEntranceSnapshot reconcile(
    List<TimelineRow<Event>> reversedRows, {
    required bool nearBottom,
    required bool loadingHistory,
    required bool isHistoryUpdate,
  }) {
    final rowKeys = List<String>.generate(
      reversedRows.length,
      (i) => resolveKey(reversedRows[i]),
      growable: false,
    );
    final keyToIndex = <String, int>{
      for (var i = 0; i < rowKeys.length; i++) rowKeys[i]: i,
    };

    // 表示から消えたキーのアニメーション状態を整理する。
    _activeAnimations.removeWhere((key) => !keyToIndex.containsKey(key));

    // 初回ロード（キャッシュあり）、または履歴読み込み完了時はベースライン登録のみ。
    if (!_initialized) {
      if (rowKeys.isNotEmpty || !loadingHistory) {
        _knownKeys.addAll(rowKeys);
        _initialized = true;
      }
      return TimelineEntranceSnapshot(rowKeys: rowKeys, keyToIndex: keyToIndex);
    }

    if ((isHistoryUpdate && _knownKeys.isEmpty) || !nearBottom) {
      _knownKeys.addAll(rowKeys);
      return TimelineEntranceSnapshot(rowKeys: rowKeys, keyToIndex: keyToIndex);
    }

    // 最下部付近でのライブ更新: 先頭から最初の既知行までを新規候補として抽出する。
    // 先頭に送信エラー行が残っている場合はスキップして直後の新着を拾う。
    final newCandidates = <String>[];
    var newMessageCount = 0;
    for (var i = 0; i < reversedRows.length; i++) {
      final row = reversedRows[i];
      if (row is MessageRow<Event> && row.item.value.status.isError) {
        continue;
      }
      final key = rowKeys[i];
      if (_knownKeys.contains(key)) {
        break;
      }
      newCandidates.add(key);
      if (row is MessageRow<Event>) {
        newMessageCount++;
      }
    }

    if (newMessageCount > 0 && newMessageCount <= maxAnimatedBatch) {
      _activeAnimations.addAll(newCandidates);
    }

    _knownKeys.addAll(rowKeys);
    return TimelineEntranceSnapshot(rowKeys: rowKeys, keyToIndex: keyToIndex);
  }

  /// 指定キーが現在アニメーション対象かどうか。
  bool shouldAnimate(String key) => _activeAnimations.contains(key);

  /// アニメーション完了・破棄時に呼び出し、再発火を防ぐ。
  void markCompleted(String key) {
    _activeAnimations.remove(key);
  }

  /// ルーム切替時などに追跡状態をすべて初期化する。
  void reset() {
    _initialized = false;
    _knownKeys.clear();
    _activeAnimations.clear();
    _eventIdToKey.clear();
    _txIdToKey.clear();
  }
}
