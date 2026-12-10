// コンポーザの返信先・編集対象（ルーム × スレッドごと）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/matrix.dart';
import 'package:meta/meta.dart';

@immutable
class ComposerTarget {
  const ComposerTarget({this.replyTo, this.editing});
  final Event? replyTo;
  final Event? editing;

  bool get isEmpty => replyTo == null && editing == null;
}

/// キーは `roomId` または `roomId|threadRootId`。
class ComposerTargetNotifier extends Notifier<ComposerTarget> {
  ComposerTargetNotifier(this.key);
  final String key;

  @override
  ComposerTarget build() => const ComposerTarget();

  void reply(Event e) => state = ComposerTarget(replyTo: e);
  void edit(Event e) => state = ComposerTarget(editing: e);
  void clear() => state = const ComposerTarget();
}

final composerTargetProvider =
    NotifierProvider.family<ComposerTargetNotifier, ComposerTarget, String>(
        ComposerTargetNotifier.new);

String composerKey(String roomId, [String? threadRootId]) =>
    threadRootId == null ? roomId : '$roomId|$threadRootId';
