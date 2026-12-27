// 設定画面の「クラッシュログ」カード。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show CrashLogEntry;

import '../../app/l10n.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/crash_log_settings.dart';
import '../../core/crash_log_store.dart' show crashLogStoreProvider;
import '../../core/logging.dart';
import 'crash_logs_page.dart';

class SettingsCrashLogsCard extends ConsumerStatefulWidget {
  const SettingsCrashLogsCard({super.key});

  @override
  ConsumerState<SettingsCrashLogsCard> createState() =>
      _SettingsCrashLogsCardState();
}

class _SettingsCrashLogsCardState extends ConsumerState<SettingsCrashLogsCard> {
  List<CrashLogEntry>? _logs;
  bool _busy = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLogs());
  }

  Future<void> _loadLogs() async {
    final generation = ++_loadGeneration;
    try {
      final logs = await ref.read(crashLogStoreProvider).listLogs();
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _logs = logs);
    } catch (e, s) {
      log('crash').warning('クラッシュログの一覧を読み込めませんでした', e, s);
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _logs = const []);
    }
  }

  Future<void> _setEnabled(bool enabled) async {
    try {
      await ref.read(crashLogSettingsProvider.notifier).setEnabled(enabled);
    } catch (e, s) {
      log('crash').warning('クラッシュログ設定を変更できませんでした', e, s);
    }
    if (!mounted) return;
    await _loadLogs();
  }

  Future<void> _openLogs() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CrashLogsPage()));
    if (!mounted) return;
    await _loadLogs();
  }

  Future<void> _confirmDeleteAll() async {
    if (_busy) return;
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
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(crashLogStoreProvider).deleteAllLogs();
      if (!mounted) return;
      await _loadLogs();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.settingsCrashLogsDeletedAll)));
    } catch (e, s) {
      log('crash').warning('クラッシュログを一括削除できませんでした', e, s);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsCrashLogsDeleteAllFailed('$e'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFolder() async {
    final l10n = context.l10n;
    try {
      await ref.read(crashLogStoreProvider).openDirectory();
    } catch (e, s) {
      log('crash').warning('クラッシュログのフォルダを開けませんでした', e, s);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsCrashLogsOpenFolderFailed('$e'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    final settings =
        ref.watch(crashLogSettingsProvider).value ?? const CrashLogSettings();
    final enabled = settings.enabled;
    final isDesktop = ref.watch(isDesktopPlatformProvider);
    final logs = _logs ?? const <CrashLogEntry>[];
    final count = logs.length;

    final statusText = !enabled
        ? (count == 0
              ? l10n.settingsCrashLogsStatusDisabled
              : l10n.settingsCrashLogsStatusDisabledWithLogs(count))
        : (count == 0
              ? l10n.settingsCrashLogsStatusEnabledNoLogs
              : l10n.settingsCrashLogsStatusEnabledWithLogs(count));

    return MvCard(
      shadow: false,
      color: colors.cardRaised,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.settingsCrashLogsTitle,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(l10n.settingsCrashLogsDescription, style: text.handle),
                  ],
                ),
              ),
              Switch(
                key: const Key('settings.crashLogs.enabled'),
                value: enabled,
                onChanged: (v) => unawaited(_setEnabled(v)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            statusText,
            key: const Key('settings.crashLogs.status'),
            style: text.dim,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const Key('settings.crashLogs.view'),
                onPressed: count == 0 ? null : () => unawaited(_openLogs()),
                child: Text(l10n.settingsCrashLogsView),
              ),
              if (isDesktop)
                OutlinedButton(
                  key: const Key('settings.crashLogs.openFolder'),
                  onPressed: enabled || count > 0
                      ? () => unawaited(_openFolder())
                      : null,
                  child: Text(l10n.settingsCrashLogsOpenFolder),
                ),
              OutlinedButton(
                key: const Key('settings.crashLogs.deleteAll'),
                onPressed: count == 0 || _busy
                    ? null
                    : () => unawaited(_confirmDeleteAll()),
                child: Text(l10n.settingsCrashLogsDeleteAll),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
