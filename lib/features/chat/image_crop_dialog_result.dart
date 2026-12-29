// 画像切り抜きダイアログの結果型とファイル名ヘルパー。

import 'package:material_ui/material_ui.dart';
import 'package:sardry_image_tools/sardry_image_tools.dart';

import '../../app/app.dart';
import '../../app/l10n.dart';
import '../../core/logging.dart';
import 'image_crop_dialog.dart';
import 'pending_file.dart';

/// 画像切り抜きダイアログの結果。
sealed class ImageCropDialogResult {
  const ImageCropDialogResult();
}

/// 切り抜いて添付する。
final class ImageCropDialogApplied extends ImageCropDialogResult {
  const ImageCropDialogApplied({required this.image, required this.rect});

  final CroppedImage image;
  final CropRect rect;
}

/// 切り抜きをやめて元の画像に戻す。
final class ImageCropDialogRevertOriginal extends ImageCropDialogResult {
  const ImageCropDialogRevertOriginal();
}

/// 画像を読み込めず、切り抜き画面を表示できなかった。
final class ImageCropDialogFailed extends ImageCropDialogResult {
  const ImageCropDialogFailed(this.error);

  final Object error;
}

/// 切り抜き後のファイル名を作る。
///
/// 元の拡張子を除いた名前に `_cropped` を付け、出力形式の拡張子を付ける。
/// パス区切り（`/` と `\`）より前は変更せず、最後の区切りより後ろの
/// 最後の `.` だけを拡張子とみなす。
String croppedFileName(String originalName, ImageCropFormat format) {
  final slash = originalName.lastIndexOf('/');
  final backslash = originalName.lastIndexOf(r'\');
  final separator = slash > backslash ? slash : backslash;
  final dot = originalName.lastIndexOf('.');
  final hasExtension = dot > separator + 1 && dot < originalName.length - 1;
  final base = hasExtension ? originalName.substring(0, dot) : originalName;
  final extension = switch (format) {
    ImageCropFormat.jpeg => '.jpg',
    ImageCropFormat.png => '.png',
    ImageCropFormat.webp => '.webp',
  };
  return '${base}_cropped$extension';
}

/// 送信待ちの添付ファイルを切り抜きダイアログで編集する。
///
/// キャンセル・非対応画像・失敗時は null を返す。
Future<PendingFile?> cropPendingFile(
  BuildContext context,
  PendingFile file,
) async {
  final sourceBytes = file.originalBytes ?? file.bytes;
  final sourceName = file.originalName ?? file.name;
  if (!isCroppableImage(sourceBytes)) return null;
  final l10n = context.l10n;
  final result = await showImageCropDialog(
    context,
    bytes: sourceBytes,
    name: sourceName,
    initialRect: file.cropRect,
    canRevertOriginal: file.isCropped,
  );
  switch (result) {
    case null:
      return null;
    case ImageCropDialogRevertOriginal():
      return PendingFile(sourceName, sourceBytes);
    case ImageCropDialogApplied(:final image, :final rect):
      // 全範囲パススルー時は切り抜き済み状態も解除して元へ戻す。
      if (image.isOriginal) {
        return PendingFile(sourceName, sourceBytes);
      }
      return PendingFile(
        croppedFileName(sourceName, image.format),
        image.bytes,
        originalBytes: sourceBytes,
        originalName: sourceName,
        cropRect: rect,
      );
    case ImageCropDialogFailed(:final error):
      log('chat').warning('画像の切り抜きに失敗しました: $error', error);
      rootMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(l10n.chatCropFailed('$error'))),
      );
      return null;
  }
}
