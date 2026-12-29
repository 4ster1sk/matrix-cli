// クラッシュログ画面用の Riverpod Provider と共通操作。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show CrashLogEntry, CrashLogSanitizer;

import '../../app/l10n.dart';
import '../../core/crash_log_store.dart' show crashLogStoreProvider;
import '../../core/logging.dart';

/// 保存されているクラッシュログ一覧を管理する AsyncNotifier。
class CrashLogListNotifier extends AsyncNotifier<List<CrashLogEntry>> {
  @override
  Future<List<CrashLogEntry>> build() =>
      ref.watch(crashLogStoreProvider).listLogs();

  /// 一覧を再読み込みする。
  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(crashLogStoreProvider).listLogs(),
    );
  }
}

final crashLogListProvider =
    AsyncNotifierProvider.autoDispose<
      CrashLogListNotifier,
      List<CrashLogEntry>
    >(CrashLogListNotifier.new);

/// 指定されたクラッシュログのサニタイズ済み本文を読み込む。
final crashLogContentProvider = FutureProvider.autoDispose
    .family<String, CrashLogEntry>((ref, entry) async {
      final raw = await ref.watch(crashLogStoreProvider).readLog(entry);
      return CrashLogSanitizer.instance.sanitize(raw);
    });

/// 確認ダイアログを出してから全クラッシュログを削除する共通操作。
///
/// 削除を実行した場合は `true` を返す。呼び出し元でダイアログを開く前に
/// busy ガードを立てて二重起動を防ぐこと。
Future<bool> confirmAndDeleteAllCrashLogs(
  BuildContext context,
  WidgetRef ref,
) async {
  final l10n = context.l10n;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.settingsCrashLogsDeleteAllConfirmTitle),
      content: Text(l10n.settingsCrashLogsDeleteAllConfirmBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.settingsCrashLogsDeleteAllConfirmAction),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  try {
    await ref.read(crashLogStoreProvider).deleteAllLogs();
    if (!context.mounted) return true;
    await ref.read(crashLogListProvider.notifier).refresh();
    if (!context.mounted) return true;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.settingsCrashLogsDeletedAll)));
    return true;
  } catch (e, s) {
    log('crash').warning('クラッシュログを一括削除できませんでした', e, s);
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.settingsCrashLogsDeleteAllFailed('$e'))),
    );
    return false;
  }
}

/// クラッシュログ保存フォルダを開く共通操作。
///
/// `openDirectory()` が `false` を返した場合も失敗スナックバーを表示する。
Future<void> openCrashLogsFolder(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  try {
    final opened = await ref.read(crashLogStoreProvider).openDirectory();
    if (!context.mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsCrashLogsOpenFolderUnavailable)),
      );
    }
  } catch (e, s) {
    log('crash').warning('クラッシュログのフォルダを開けませんでした', e, s);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.settingsCrashLogsOpenFolderFailed('$e'))),
    );
  }
}
