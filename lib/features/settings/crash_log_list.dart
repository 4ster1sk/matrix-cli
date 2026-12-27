// クラッシュログ一覧のリスト。

import 'package:material_ui/material_ui.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show CrashLogEntry;

import '../../app/theme.dart';
import '../chat/attachments.dart' show formatBytes;

/// クラッシュログの日時をローカル時刻で表示する。
String formatCrashLogTimestamp(DateTime timestamp) {
  final local = timestamp.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}/${two(local.month)}/'
      '${two(local.day)} ${two(local.hour)}:${two(local.minute)}:'
      '${two(local.second)}';
}

class CrashLogListPane extends StatelessWidget {
  const CrashLogListPane({
    super.key,
    required this.entries,
    required this.selectedPath,
    required this.onSelected,
  });

  final List<CrashLogEntry> entries;
  final String? selectedPath;
  final ValueChanged<CrashLogEntry> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final text = context.appText;
    return ListView.separated(
      padding: const EdgeInsets.all(MvSize.gap),
      itemCount: entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final selected = entry.path == selectedPath;
        return Material(
          color: selected
              ? colors.accentSurface.withValues(alpha: 0.45)
              : colors.cardRaised,
          shape: RoundedRectangleBorder(
            borderRadius: MvRadius.brLg,
            side: BorderSide(color: selected ? colors.accent : colors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('crashLogs.entry.${entry.fileName}'),
            borderRadius: MvRadius.brLg,
            onTap: () => onSelected(entry),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          formatCrashLogTimestamp(entry.timestamp),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(formatBytes(entry.sizeBytes), style: text.handle),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.accentSurface,
                          borderRadius: MvRadius.brPill,
                        ),
                        child: Text(
                          entry.source,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: colors.accentText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.handle.copyWith(
                            fontFamily: MvFonts.mono,
                            fontFamilyFallback: MvFonts.monoFallback,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
