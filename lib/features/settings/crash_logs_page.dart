// クラッシュログの一覧・プレビュー画面。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show CrashLogEntry;

import '../../app/l10n.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/crash_log_store.dart' show crashLogStoreProvider;
import '../../core/logging.dart';
import 'crash_log_list.dart';
import 'crash_log_preview.dart';

class CrashLogsPage extends ConsumerStatefulWidget {
  const CrashLogsPage({super.key});

  @override
  ConsumerState<CrashLogsPage> createState() => _CrashLogsPageState();
}

class _CrashLogsPageState extends ConsumerState<CrashLogsPage> {
  List<CrashLogEntry> _entries = const [];
  String? _selectedPath;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  CrashLogEntry? get _selectedEntry {
    for (final entry in _entries) {
      if (entry.path == _selectedPath) return entry;
    }
    return null;
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final entries = await ref.read(crashLogStoreProvider).listLogs();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _entries = entries;
        _loading = false;
        _error = null;
        if (_selectedPath == null ||
            !entries.any((e) => e.path == _selectedPath)) {
          _selectedPath = entries.isEmpty ? null : entries.first.path;
        }
      });
    } catch (e, s) {
      log('crash').warning('クラッシュログの一覧を読み込めませんでした', e, s);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _confirmDeleteAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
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
      try {
        await ref.read(crashLogStoreProvider).deleteAllLogs();
        if (!mounted) return;
        await _load();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.settingsCrashLogsDeletedAll)),
        );
      } catch (e, s) {
        log('crash').warning('クラッシュログを一括削除できませんでした', e, s);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.settingsCrashLogsDeleteAllFailed('$e'))),
        );
      }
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

  void _onSelected(CrashLogEntry entry, {required bool wide}) {
    if (wide) {
      setState(() => _selectedPath = entry.path);
      return;
    }
    unawaited(
      Navigator.of(context)
          .push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => CrashLogDetailPage(entry: entry),
            ),
          )
          .then((deleted) {
            if (!mounted) return;
            if (deleted == true) unawaited(_load());
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l10n = context.l10n;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final isDesktop = ref.watch(isDesktopPlatformProvider);
    final selected = _selectedEntry;
    return Scaffold(
      backgroundColor: colors.base,
      appBar: AppBar(
        title: Text(l10n.settingsCrashLogsPageTitle),
        backgroundColor: colors.base,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (isDesktop)
            IconButton(
              key: const Key('crashLogs.openFolder'),
              tooltip: l10n.settingsCrashLogsOpenFolder,
              onPressed: () => unawaited(_openFolder()),
              icon: const Icon(Icons.folder_open_outlined),
            ),
          if (_entries.isNotEmpty)
            IconButton(
              key: const Key('crashLogs.deleteAll'),
              tooltip: l10n.settingsCrashLogsDeleteAll,
              onPressed: _busy ? null : () => unawaited(_confirmDeleteAll()),
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: SafeArea(top: false, child: _buildBody(context, wide, selected)),
    );
  }

  Widget _buildBody(BuildContext context, bool wide, CrashLogEntry? selected) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: colors.danger),
              const SizedBox(height: 8),
              Text(
                l10n.settingsCrashLogsLoadFailed(_error!),
                textAlign: TextAlign.center,
                style: text.dim,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => unawaited(_load()),
                child: Text(l10n.settingsCrashLogsRetry),
              ),
            ],
          ),
        ),
      );
    }
    if (_entries.isEmpty) {
      return Center(child: Text(l10n.settingsCrashLogsEmpty, style: text.dim));
    }
    final list = CrashLogListPane(
      entries: _entries,
      selectedPath: wide ? _selectedPath : null,
      onSelected: (entry) => _onSelected(entry, wide: wide),
    );
    if (!wide) return list;
    return Padding(
      padding: const EdgeInsets.all(MvSize.gap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 340, child: MvCard(shadow: false, child: list)),
          const SizedBox(width: MvSize.gap),
          Expanded(
            child: MvCard(
              shadow: false,
              child: selected == null
                  ? Center(
                      child: Text(
                        l10n.settingsCrashLogsPreviewPlaceholder,
                        style: text.dim,
                      ),
                    )
                  : CrashLogPreviewPane(
                      entry: selected,
                      onDeleted: () => unawaited(_load()),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
