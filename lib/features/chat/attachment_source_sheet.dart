// モバイルで添付するファイルの種類（写真・動画・ファイル）を選ぶボトムシート。

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';

enum AttachmentSource {
  image,
  video,
  file;

  FileType get fileType => switch (this) {
    AttachmentSource.image => FileType.image,
    AttachmentSource.video => FileType.video,
    AttachmentSource.file => FileType.any,
  };
}

/// 表示中の添付ソース選択シートのハンドル。
///
/// ルーム切替や Composer の破棄時に [dismiss] でシートを閉じられる。
class AttachmentSourceSheet {
  AttachmentSourceSheet._(this._navigator, this._route);

  final NavigatorState _navigator;
  final ModalBottomSheetRoute<AttachmentSource> _route;
  bool _dismissed = false;

  /// シートで選択された添付ソース。キャンセル時は null。
  Future<AttachmentSource?> get future => _route.popped;

  /// シートを閉じて [future] を null で完了させる。
  void dismiss() {
    if (_dismissed) return;
    _dismissed = true;
    if (_route.isActive) {
      _navigator.removeRoute(_route);
    }
  }
}

/// 添付ソースを選ぶボトムシートを表示する。
AttachmentSourceSheet showAttachmentSourceSheet(BuildContext context) {
  final colors = context.appColors;
  final navigator = Navigator.of(context, rootNavigator: true);
  final localizations = MaterialLocalizations.of(context);
  final route = ModalBottomSheetRoute<AttachmentSource>(
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const Key('composer.attachSource.image'),
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(l10n.chatAttachSourcePhoto),
                onTap: () =>
                    Navigator.pop(sheetContext, AttachmentSource.image),
              ),
              ListTile(
                key: const Key('composer.attachSource.video'),
                leading: const Icon(Icons.video_library_outlined),
                title: Text(l10n.chatAttachSourceVideo),
                onTap: () =>
                    Navigator.pop(sheetContext, AttachmentSource.video),
              ),
              ListTile(
                key: const Key('composer.attachSource.file'),
                leading: const Icon(Icons.insert_drive_file_outlined),
                title: Text(l10n.chatAttachSourceFile),
                onTap: () => Navigator.pop(sheetContext, AttachmentSource.file),
              ),
            ],
          ),
        ),
      );
    },
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    isScrollControlled: false,
    barrierLabel: localizations.scrimLabel,
    barrierOnTapHint: localizations.scrimOnTapHint(
      localizations.bottomSheetLabel,
    ),
    backgroundColor: colors.card,
    modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor,
    showDragHandle: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: MvRadius.card),
    ),
  );
  navigator.push(route);
  return AttachmentSourceSheet._(navigator, route);
}
