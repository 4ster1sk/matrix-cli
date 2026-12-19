// 添付ファイルの前処理（HEIC 変換・EXIF 除去・HEIC 一括確認ダイアログ）。

import 'package:material_ui/material_ui.dart';
import 'package:sardry_image_tools/sardry_image_tools.dart'
    show PreparedAttachment, RawAttachment, prepareAttachments;

import '../../app/l10n.dart';
import '../../core/logging.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../platform/heic_converter.dart';

export 'package:sardry_image_tools/sardry_image_tools.dart'
    show PreparedAttachment, RawAttachment;

/// 未変換 HEIC の添付確認ダイアログ。承認なら `true`、拒否・外側タップなら `false` または `null`。
Future<bool?> showHeicAttachConfirmDialog(
  BuildContext context, {
  required List<String> heicFileNames,
  required bool hasOtherFiles,
}) {
  final l10n = context.l10n;
  final count = heicFileNames.length;
  final message = count == 1
      ? l10n.chatHeicAttachConfirmMessageSingle(heicFileNames.first)
      : l10n.chatHeicAttachConfirmMessageMultiple(
          count,
          _summarizeNames(heicFileNames, l10n),
        );
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.chatHeicAttachConfirmTitle),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            hasOtherFiles
                ? l10n.chatHeicAttachExcludeAction
                : l10n.commonCancel,
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.chatHeicAttachConfirmAction),
        ),
      ],
    ),
  );
}

String _summarizeNames(List<String> names, AppLocalizations l10n) {
  if (names.length > 3) {
    return l10n.chatHeicAttachConfirmNamesOverflow(
      names.take(3).join('、'),
      names.length - 3,
    );
  }
  return names.join('、');
}

/// 添付ファイルを前処理して返す。
///
/// 非 HEIC はメタデータを除去する。HEIC は [heicConverter] で JPEG 変換を試み、
/// 成功すればメタデータ除去 + `.jpg` リネーム、失敗すれば未変換 HEIC として扱う。
/// 未変換 HEIC が 1 件以上ある場合のみ確認ダイアログを 1 回表示し、承認なら
/// 元の順序で全件、拒否なら未変換 HEIC を除いたリストを返す。
Future<List<PreparedAttachment>> prepareAttachmentsForComposer(
  List<RawAttachment> files, {
  required BuildContext context,
  required HeicToJpegConverter heicConverter,
}) {
  return prepareAttachments(
    files,
    heicConverter: heicConverter,
    confirmUnconvertedHeic: (heicFileNames, {required hasOtherFiles}) async {
      if (!context.mounted) return false;
      final result = await showHeicAttachConfirmDialog(
        context,
        heicFileNames: heicFileNames,
        hasOtherFiles: hasOtherFiles,
      );
      return result == true;
    },
    onWarning: (message, [error, stackTrace]) =>
        log('chat').warning(message, error, stackTrace),
  );
}
