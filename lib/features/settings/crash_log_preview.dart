// クラッシュログのプレビューと詳細画面。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show CrashLogEntry;

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/crash_log_store.dart' show crashLogStoreProvider;
import '../../core/logging.dart';
import 'crash_log_list.dart';
import 'crash_log_providers.dart';

class CrashLogPreviewPane extends ConsumerStatefulWidget {
  const CrashLogPreviewPane({super.key, required this.entry, this.onDeleted});

  final CrashLogEntry entry;
  final VoidCallback? onDeleted;

  @override
  ConsumerState<CrashLogPreviewPane> createState() =>
      _CrashLogPreviewPaneState();
}

class _CrashLogPreviewPaneState extends ConsumerState<CrashLogPreviewPane> {
  bool _busy = false;

  Future<void> _copy(String content) async {
    if (_busy) return;
    final entry = widget.entry;
    final l10n = context.l10n;
    try {
      await Clipboard.setData(ClipboardData(text: content));
      if (!mounted || widget.entry.path != entry.path) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.settingsCrashLogsCopied)));
    } catch (e, s) {
      log('crash').warning('クラッシュログをコピーできませんでした', e, s);
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    final entry = widget.entry;
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final saved = await ref
          .read(crashLogStoreProvider)
          .exportLog(
            entry,
            dialogTitle: l10n.settingsCrashLogsExportDialogTitle,
          );
      if (!mounted) return;
      if (saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.settingsCrashLogsExported(entry.fileName)),
          ),
        );
      }
    } catch (e, s) {
      log('crash').warning('クラッシュログを書き出せませんでした', e, s);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsCrashLogsExportFailed('$e'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final entry = widget.entry;
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      await ref.read(crashLogStoreProvider).deleteLog(entry);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsCrashLogsDeleted(entry.fileName))),
      );
      widget.onDeleted?.call();
    } catch (e, s) {
      log('crash').warning('クラッシュログを削除できませんでした', e, s);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsCrashLogsDeleteFailed('$e'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    final contentAsync = ref.watch(crashLogContentProvider(widget.entry));
    final content = contentAsync.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.entry.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${widget.entry.source} · ${formatCrashLogTimestamp(widget.entry.timestamp)}',
                style: text.handle,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const Key('crashLogs.copy'),
                    onPressed: content == null || _busy
                        ? null
                        : () => unawaited(_copy(content)),
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(l10n.settingsCrashLogsCopy),
                  ),
                  OutlinedButton.icon(
                    key: const Key('crashLogs.save'),
                    onPressed: content == null || _busy
                        ? null
                        : () => unawaited(_export()),
                    icon: const Icon(Icons.file_download_outlined, size: 16),
                    label: Text(l10n.settingsCrashLogsSave),
                  ),
                  OutlinedButton.icon(
                    key: const Key('crashLogs.delete'),
                    onPressed: _busy ? null : () => unawaited(_delete()),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colors.danger,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 16),
                    label: Text(l10n.settingsCrashLogsDelete),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: _buildBody(context, contentAsync)),
      ],
    );
  }

  Widget _buildBody(BuildContext context, AsyncValue<String> contentAsync) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    return contentAsync.when(
      loading: () => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(l10n.settingsCrashLogsLoading, style: text.dim),
          ],
        ),
      ),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: colors.danger),
              const SizedBox(height: 8),
              Text(
                l10n.settingsCrashLogsReadFailed('$error'),
                textAlign: TextAlign.center,
                style: text.dim,
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () =>
                    ref.invalidate(crashLogContentProvider(widget.entry)),
                child: Text(l10n.settingsCrashLogsRetry),
              ),
            ],
          ),
        ),
      ),
      data: (content) => SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: SelectableText(
          content,
          style: MvFonts.monoStyle.copyWith(
            fontSize: 12,
            height: 1.45,
            color: colors.text,
          ),
        ),
      ),
    );
  }
}

class CrashLogDetailPage extends StatelessWidget {
  const CrashLogDetailPage({super.key, required this.entry});

  final CrashLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: colors.base,
      appBar: AppBar(
        title: Text(l10n.settingsCrashLogsDetailTitle),
        backgroundColor: colors.base,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(MvSize.gap),
          child: CrashLogPreviewPane(
            entry: entry,
            onDeleted: () => Navigator.of(context).pop(true),
          ),
        ),
      ),
    );
  }
}
