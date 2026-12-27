// クラッシュログのプレビューと詳細画面。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show CrashLogEntry, CrashLogSanitizer;

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../core/crash_log_store.dart' show crashLogStoreProvider;
import '../../core/logging.dart';
import 'crash_log_list.dart';

class CrashLogPreviewPane extends ConsumerStatefulWidget {
  const CrashLogPreviewPane({super.key, required this.entry, this.onDeleted});

  final CrashLogEntry entry;
  final VoidCallback? onDeleted;

  @override
  ConsumerState<CrashLogPreviewPane> createState() =>
      _CrashLogPreviewPaneState();
}

class _CrashLogPreviewPaneState extends ConsumerState<CrashLogPreviewPane> {
  String? _content;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load(notifyLoading: false));
  }

  @override
  void didUpdateWidget(covariant CrashLogPreviewPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.path != widget.entry.path) {
      _content = null;
      _error = null;
      _loading = true;
      unawaited(_load(notifyLoading: false));
    }
  }

  Future<void> _load({bool notifyLoading = true}) async {
    final generation = ++_loadGeneration;
    final entry = widget.entry;
    if (notifyLoading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final raw = await ref.read(crashLogStoreProvider).readLog(entry);
      final sanitized = CrashLogSanitizer.instance.sanitize(raw);
      if (!mounted || generation != _loadGeneration) return;
      if (widget.entry.path != entry.path) return;
      setState(() {
        _content = sanitized;
        _loading = false;
      });
    } catch (e, s) {
      log('crash').warning('クラッシュログを読み込めませんでした', e, s);
      if (!mounted || generation != _loadGeneration) return;
      if (widget.entry.path != entry.path) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _copy() async {
    if (_busy) return;
    final entry = widget.entry;
    final content = _content;
    if (content == null) return;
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
                    onPressed: _content == null || _busy
                        ? null
                        : () => unawaited(_copy()),
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(l10n.settingsCrashLogsCopy),
                  ),
                  OutlinedButton.icon(
                    key: const Key('crashLogs.save'),
                    onPressed: _content == null || _busy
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
        Expanded(child: _buildBody(context)),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(l10n.settingsCrashLogsLoading, style: text.dim),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: colors.danger),
              const SizedBox(height: 8),
              Text(
                l10n.settingsCrashLogsReadFailed(_error!),
                textAlign: TextAlign.center,
                style: text.dim,
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => unawaited(_load()),
                child: Text(l10n.settingsCrashLogsRetry),
              ),
            ],
          ),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: SelectableText(
        _content ?? '',
        style: MvFonts.monoStyle.copyWith(
          fontSize: 12,
          height: 1.45,
          color: colors.text,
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
