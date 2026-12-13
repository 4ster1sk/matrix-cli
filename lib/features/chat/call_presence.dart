// タイムラインに流れる通話メンバーシップのイベントから「通話に参加した／退出した」を判定する。
//
// 通話の参加状態は次のイベントで表される（voice/rtc/call_membership.dart）。
// - `org.matrix.msc3401.call.member`（state event、デバイスごとの state_key）
//   参加で content を送り、退出で `{}` を送る。参加中は期限を延ばすために
//   同じ内容（`created_ts` 付き）を数分おきに送り直す。
// - `m.rtc.member`（sticky event）
//   参加中は sticky の期限（60 分）が切れる前に送り直し、退出で `member.membership: leave` を送る。
//
// 送り直しは入退室ではないので出さない。判定の手がかり:
// - state event は `unsigned.prev_content`（直前の状態）と比べる。
//   直前も参加中で `created_ts` が無い content は、新しい参加で上書きしたもの
//   （異常終了したあとの参加し直しなど）とみなす。送り直しには必ず `created_ts` が付く。
// - sticky event には直前の状態が付かないので、タイムラインを古い順にたどって覚えておく。
//
// Flutter に依存しない純粋な Dart。

import 'package:meta/meta.dart';

import '../voice/rtc/call_membership.dart';

/// 通話への入退室。
enum CallPresenceChange { joined, left }

/// 判定に使うイベント 1 件分の情報（matrix SDK の Event から作る）。
@immutable
class CallMemberEventInfo {
  const CallMemberEventInfo({
    required this.eventId,
    required this.type,
    required this.content,
    required this.sender,
    required this.originServerTs,
    this.stateKey,
    this.prevContent,
  });

  final String eventId;
  final String type;
  final Map<String, Object?> content;
  final String sender;
  final int originServerTs;

  /// state event なら state_key。sticky event は null。
  final String? stateKey;

  /// state event の `unsigned.prev_content`。直前の状態が無ければ null。
  final Map<String, Object?>? prevContent;
}

/// 通話メンバーシップのイベント型か。
bool isCallMemberEventType(String type) =>
    type == kCallMemberEventType ||
    type == kRtcMemberEventType ||
    type == kRtcMemberUnstableEventType;

/// content が通話（`m.call`）に参加中のメンバーシップを含むか。
bool _hasActiveCallMembership(
  String type,
  Map<String, Object?> content, {
  required String sender,
  required int originServerTs,
}) => parseRtcMemberships(
  type: type,
  content: content,
  sender: sender,
  originServerTs: originServerTs,
).any((m) => m.application == kCallApplication);

/// state event 1 件の入退室。送り直し・関係のない変更は null。
CallPresenceChange? callMemberStateChange(CallMemberEventInfo e) {
  final now = _hasActiveCallMembership(
    e.type,
    e.content,
    sender: e.sender,
    originServerTs: e.originServerTs,
  );
  final prevContent = e.prevContent;
  final prev =
      prevContent != null &&
      _hasActiveCallMembership(
        e.type,
        prevContent,
        sender: e.sender,
        originServerTs: e.originServerTs,
      );
  if (now && !prev) return CallPresenceChange.joined;
  if (!now && prev) return CallPresenceChange.left;
  if (now && prev && !e.content.containsKey('created_ts')) {
    // 送り直しなら created_ts が付く。無いのは新しい参加で上書きしたとき。
    return CallPresenceChange.joined;
  }
  return null;
}

/// sticky event の入退室を、古い順に渡されたイベントから判定する。
class _StickyPresenceTracker {
  /// `sender|sticky_key` → 最後に参加中だった sticky event の時刻。退出済みなら null。
  final Map<String, int?> _lastActiveTs = {};

  CallPresenceChange? feed(CallMemberEventInfo e) {
    final stickyKey =
        e.content['sticky_key'] ?? e.content['msc4354_sticky_key'];
    final key = '${e.sender}|${stickyKey is String ? stickyKey : ''}';
    final known = _lastActiveTs.containsKey(key);
    final lastActive = _lastActiveTs[key];
    final active = _hasActiveCallMembership(
      e.type,
      e.content,
      sender: e.sender,
      originServerTs: e.originServerTs,
    );
    if (active) {
      _lastActiveTs[key] = e.originServerTs;
      // 直前も参加中で、まだ sticky の期限内なら送り直し。
      final stillActive =
          lastActive != null &&
          e.originServerTs - lastActive < kStickyDurationMs;
      return stillActive ? null : CallPresenceChange.joined;
    }
    if (!isLeftMembershipContent(e.content)) return null; // 解析できない content
    _lastActiveTs[key] = null;
    // 退出済みと分かっているところへの重ねての退出は出さない。
    if (known && lastActive == null) return null;
    return CallPresenceChange.left;
  }
}

/// タイムラインのイベント（古い順）のうち、入退室として表示するものを返す。
/// 戻り値は eventId → 入退室。通話メンバーシップ以外のイベントは無視する。
Map<String, CallPresenceChange> computeCallPresenceChanges(
  Iterable<CallMemberEventInfo> oldestFirst,
) {
  final out = <String, CallPresenceChange>{};
  final sticky = _StickyPresenceTracker();
  for (final e in oldestFirst) {
    if (!isCallMemberEventType(e.type)) continue;
    final change = e.stateKey != null
        ? callMemberStateChange(e)
        : sticky.feed(e);
    if (change != null) out[e.eventId] = change;
  }
  return out;
}
