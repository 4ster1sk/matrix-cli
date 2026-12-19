// 添付ファイルの前処理（HEIC 変換・EXIF 除去・HEIC 一括確認ダイアログ）。

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../core/logging.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../platform/heic_converter.dart';
import 'image_metadata_sanitizer.dart';

/// 読み込み直後の添付ファイル。
class RawAttachment {
  const RawAttachment(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

/// 前処理（HEIC 変換・メタデータ除去）済みの添付ファイル。
class PreparedAttachment {
  const PreparedAttachment(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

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
}) async {
  if (files.isEmpty) return const [];
  final prepared = List<PreparedAttachment?>.filled(files.length, null);
  final unconverted = <int, RawAttachment>{};

  for (var i = 0; i < files.length; i++) {
    final file = files[i];
    if (isHeicBytes(file.bytes, fileName: file.name)) {
      final converted = await _convertHeic(file, heicConverter);
      if (converted != null) {
        final sanitized = await _sanitizeOrOriginal(converted, file.name);
        prepared[i] = PreparedAttachment(
          replaceExtensionWithJpg(file.name),
          sanitized,
        );
      } else {
        unconverted[i] = file;
      }
    } else {
      final sanitized = await _sanitizeOrOriginal(file.bytes, file.name);
      prepared[i] = PreparedAttachment(file.name, sanitized);
    }
  }

  if (unconverted.isNotEmpty) {
    var confirmed = false;
    if (context.mounted) {
      confirmed = await _confirmUnconvertedHeic(
        context,
        unconverted.values.map((f) => f.name).toList(),
        hasOtherFiles: files.length > unconverted.length,
      );
    }
    if (confirmed) {
      unconverted.forEach((index, file) {
        prepared[index] = PreparedAttachment(file.name, file.bytes);
      });
    }
  }

  return [for (final file in prepared) ?file];
}

Future<Uint8List> _sanitizeOrOriginal(Uint8List bytes, String name) async {
  try {
    return await sanitizeImageMetadata(bytes);
  } on Object catch (e, s) {
    log('chat').warning('画像メタデータを除去できませんでした: $name', e, s);
    return bytes;
  }
}

Future<Uint8List?> _convertHeic(
  RawAttachment file,
  HeicToJpegConverter converter,
) async {
  try {
    final converted = await converter(file.bytes, quality: 90);
    if (converted == null) return null;
    if (converted.length < 3 ||
        converted[0] != 0xFF ||
        converted[1] != 0xD8 ||
        converted[2] != 0xFF) {
      log('chat').warning('HEIC 変換結果が JPEG ではありません: ${file.name}');
      return null;
    }
    return converted;
  } on Object catch (e, s) {
    log('chat').warning('HEIC の変換に失敗しました: ${file.name}', e, s);
    return null;
  }
}

Future<bool> _confirmUnconvertedHeic(
  BuildContext context,
  List<String> names, {
  required bool hasOtherFiles,
}) async {
  final result = await showHeicAttachConfirmDialog(
    context,
    heicFileNames: names,
    hasOtherFiles: hasOtherFiles,
  );
  return result == true;
}
