// 配信の視聴状態（watchedStreamIds）の管理と移行・prune のユニットテスト。

import 'package:flutter_test/flutter_test.dart';
import 'package:sardry/features/voice/controller/voice_track_subscriptions.dart';

void main() {
  VoiceTrackSubscriptionController createController() =>
      VoiceTrackSubscriptionController(
        allRooms: () => const [],
        keyForIdentity: (identity) => identity,
        isDeafened: () => false,
        isStreamAudioMuted: (_) => false,
      );

  group('VoiceTrackSubscriptionController 視聴状態', () {
    test('addLocalWatch / removeLocalWatch / clearWatched で視聴状態を更新する', () {
      final controller = createController();
      controller.addLocalWatch('a|screenShare');
      controller.addLocalWatch('b|camera');
      expect(controller.watchedStreamIds, {'a|screenShare', 'b|camera'});

      controller.removeLocalWatch('a|screenShare');
      expect(controller.watchedStreamIds, {'b|camera'});

      controller.clearWatched();
      expect(controller.watchedStreamIds, isEmpty);
    });

    test('migrateWatchedIds はハッシュ化 ID を正規キーへ移行する', () {
      final controller = createController();
      controller.addLocalWatch('hashA|screenShare');
      controller.addLocalWatch('keep|camera');

      controller.migrateWatchedIds({'hashA': '@alice:example.org|DEV1'});

      expect(controller.watchedStreamIds, {
        '@alice:example.org|DEV1|screenShare',
        'keep|camera',
      });
    });

    test('pruneToActive は存在しない配信だけを削除し、変化の有無を返す', () {
      final controller = createController();
      controller.addLocalWatch('a|screenShare');
      controller.addLocalWatch('b|camera');

      expect(controller.pruneToActive({'a|screenShare', 'b|camera'}), isFalse);
      expect(controller.watchedStreamIds, {'a|screenShare', 'b|camera'});

      expect(controller.pruneToActive({'a|screenShare'}), isTrue);
      expect(controller.watchedStreamIds, {'a|screenShare'});
    });
  });
}
