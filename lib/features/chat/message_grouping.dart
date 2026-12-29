// Discord 風のメッセージのまとめ表示と日付の区切り。
//
// 同じ送信者が 5 分以内に続けて送ったメッセージは 1 つのグループにまとめ、
// 2 通目以降はアバターと名前を省略する。日付が変わる位置に区切り線を入れる。

import 'package:meta/meta.dart';

import '../../l10n/generated/app_localizations.dart';

const groupingWindow = Duration(minutes: 5);

/// グループ化の判定に使う、メッセージ 1 件分の情報。
@immutable
class GroupableItem<T> {
  const GroupableItem({
    required this.value,
    required this.senderId,
    required this.time,
    this.isMessage = true,
    this.isReply = false,
    this.groupContext,
  });

  final T value;
  final String senderId;
  final DateTime time;

  /// 通常のメッセージかどうか（false は入退室などのシステム表示）。
  final bool isMessage;

  /// 返信は Discord と同じく新しいグループとして表示する。
  final bool isReply;

  /// グループを区切る文脈（インライン表示されたスレッド返信の root ID など）。
  /// 前後のメッセージで値が異なる場合は同じグループにまとめない。
  final String? groupContext;
}

sealed class TimelineRow<T> {
  const TimelineRow();
}

final class DateSeparatorRow<T> extends TimelineRow<T> {
  const DateSeparatorRow(this.date);

  /// 日付（時刻は 0:00）。
  final DateTime date;

  @override
  bool operator ==(Object other) =>
      other is DateSeparatorRow<T> && other.date == date;
  @override
  int get hashCode => date.hashCode;
  @override
  String toString() => 'Date(${date.year}-${date.month}-${date.day})';
}

final class MessageRow<T> extends TimelineRow<T> {
  const MessageRow(this.item, {required this.isGroupStart});

  final GroupableItem<T> item;

  /// グループの先頭（アバターと名前を表示する）かどうか。
  final bool isGroupStart;

  @override
  String toString() => 'Msg(${item.value}${isGroupStart ? ' start' : ''})';
}

DateTime _day(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day);
}

/// [items] は古い順。戻り値も古い順。
List<TimelineRow<T>> groupMessages<T>(List<GroupableItem<T>> items) {
  final rows = <TimelineRow<T>>[];
  GroupableItem<T>? prev;
  for (final item in items) {
    final day = _day(item.time);
    final newDay = prev == null || _day(prev.time) != day;
    if (newDay) rows.add(DateSeparatorRow<T>(day));

    final continues =
        !newDay &&
        item.isMessage &&
        prev.isMessage &&
        !item.isReply &&
        prev.groupContext == item.groupContext &&
        prev.senderId == item.senderId &&
        item.time.difference(prev.time) <= groupingWindow &&
        !item.time.isBefore(prev.time);
    rows.add(MessageRow<T>(item, isGroupStart: !continues));
    prev = item;
  }
  return rows;
}

/// 「5分前」「昨日 14:03」などの表示。
String formatRelativeTime(
  DateTime time,
  AppLocalizations l10n, {
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final t = time.toLocal();
  final diff = n.difference(t);
  String hm() =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (diff.isNegative || diff.inSeconds < 60) return l10n.chatTimeJustNow;
  if (diff.inMinutes < 60) return l10n.chatTimeMinutesAgo(diff.inMinutes);
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final days = today.difference(day).inDays;
  if (days == 0) return hm();
  if (days == 1) return l10n.chatTimeYesterday(hm());
  if (t.year == n.year) return l10n.chatTimeThisYear(t.month, t.day, hm());
  return l10n.chatTimeOtherYear(t.year, t.month, t.day, hm());
}

/// 日付区切りの表示（「2026年12月10日」）。
String formatDateSeparator(DateTime date, AppLocalizations l10n) =>
    l10n.chatDateSeparator(date.year, date.month, date.day);
