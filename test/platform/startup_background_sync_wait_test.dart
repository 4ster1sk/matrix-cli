// 起動時に headless 巡回の完了を待つ処理のテスト。

import 'package:flutter_test/flutter_test.dart';
import 'package:sardry/main.dart'
    show waitForBackgroundSyncIdleBeforeMainDbOpen;

void main() {
  group('waitForBackgroundSyncIdleBeforeMainDbOpen', () {
    test('待機が完了したら警告を出さない', () async {
      final warnings = <String>[];

      await waitForBackgroundSyncIdleBeforeMainDbOpen(
        waitForIdle: () async => true,
        onWarning: (message, [error, stackTrace]) => warnings.add(message),
      );

      expect(warnings, isEmpty);
    });

    test('タイムアウト（false）なら警告ログを記録して続行する', () async {
      final warnings = <String>[];

      await waitForBackgroundSyncIdleBeforeMainDbOpen(
        waitForIdle: () async => false,
        onWarning: (message, [error, stackTrace]) => warnings.add(message),
      );

      expect(warnings, ['バックグラウンド同期の完了待ちがタイムアウトしたため続行します']);
    });

    test('例外なら失敗の警告ログを記録して続行する', () async {
      final warnings = <String>[];
      final error = StateError('channel failed');

      await waitForBackgroundSyncIdleBeforeMainDbOpen(
        waitForIdle: () async => throw error,
        onWarning: (message, [cause, stackTrace]) {
          warnings.add(message);
          expect(cause, error);
        },
      );

      expect(warnings, ['バックグラウンド同期の完了待ちに失敗したため続行します']);
    });
  });
}
