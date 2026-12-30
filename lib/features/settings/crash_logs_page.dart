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
import 'crash_log_list.dart';
import 'crash_log_preview.dart';
import 'crash_log_providers.dart';

class CrashLogsPage extends ConsumerStatefulWidget {
  const CrashLogsPage({super.key});

  @override
  ConsumerState<CrashLogsPage> createState() => _CrashLogsPageState();
}

class _CrashLogsPageState extends ConsumerState<CrashLogsPage> {
  String? _selectedPath;
  bool _busy = false;

  CrashLogEntry? _resolveSelected(List<CrashLogEntry> entries) {
    if (entries.isEmpty) return null;
    for (final entry in entries) {
      if (entry.path == _selectedPath) return entry;
    }
    return entries.first;
  }

  Future<void> _confirmDeleteAll() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await confirmAndDeleteAllCrashLogs(context, ref);
    } finally {
      if (mounted) setState(() => _busy = false);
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
            if (deleted == true) {
              unawaited(ref.read(crashLogListProvider.notifier).refresh());
            }
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l10n = context.l10n;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final isDesktop = ref.watch(isDesktopPlatformProvider);
    final entriesAsync = ref.watch(crashLogListProvider);
    final hasEntries = entriesAsync.value?.isNotEmpty ?? false;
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
              onPressed: () => unawaited(openCrashLogsFolder(context, ref)),
              icon: const Icon(Icons.folder_open_outlined),
            ),
          if (hasEntries)
            IconButton(
              key: const Key('crashLogs.deleteAll'),
              tooltip: l10n.settingsCrashLogsDeleteAll,
              onPressed: _busy ? null : () => unawaited(_confirmDeleteAll()),
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _buildBody(context, wide, entriesAsync),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    bool wide,
    AsyncValue<List<CrashLogEntry>> entriesAsync,
  ) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    return entriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: colors.danger),
              const SizedBox(height: 8),
              Text(
                l10n.settingsCrashLogsLoadFailed('$error'),
                textAlign: TextAlign.center,
                style: text.dim,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => unawaited(
                  ref.read(crashLogListProvider.notifier).refresh(),
                ),
                child: Text(l10n.settingsCrashLogsRetry),
              ),
            ],
          ),
        ),
      ),
      data: (entries) {
        if (entries.isEmpty) {
          return Center(
            child: Text(l10n.settingsCrashLogsEmpty, style: text.dim),
          );
        }
        final selected = _resolveSelected(entries);
        final list = CrashLogListPane(
          entries: entries,
          selectedPath: wide ? selected?.path : null,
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
                          onDeleted: () => unawaited(
                            ref.read(crashLogListProvider.notifier).refresh(),
                          ),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
