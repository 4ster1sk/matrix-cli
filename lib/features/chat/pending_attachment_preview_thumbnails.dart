// 送信待ち添付画像プレビューの下部サムネイルストリップ。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/responsive.dart';
import '../../app/theme.dart';
import 'pending_file.dart';

/// 非選択サムネイルを少しグレー寄りに暗くするフィルタ（彩度 0.35・輝度 0.55）。
const _unselectedThumbnailColorFilter = ColorFilter.matrix(<double>[
  0.2685,
  0.2557,
  0.0258,
  0,
  0,
  0.0760,
  0.4482,
  0.0258,
  0,
  0,
  0.0760,
  0.2557,
  0.2183,
  0,
  0,
  0,
  0,
  0,
  1,
  0,
]);

/// 下部に並ぶ角丸サムネイル一覧。
class PendingAttachmentPreviewThumbnailStrip extends StatelessWidget {
  const PendingAttachmentPreviewThumbnailStrip({
    super.key,
    required this.files,
    required this.selectedIndex,
    required this.visible,
    required this.onSelect,
  });

  final List<PendingFile> files;
  final int selectedIndex;
  final bool visible;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final compact = isCompactLayout(context);
    final dimension = compact ? 44.0 : 48.0;
    return IgnorePointer(
      key: const Key('pendingAttachmentPreview.thumbnails.ignorePointer'),
      ignoring: !visible,
      child: AnimatedOpacity(
        key: const Key('pendingAttachmentPreview.thumbnails.opacity'),
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 180),
        child: SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            color: colors.background.withValues(alpha: 0.72),
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < files.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _ThumbnailTile(
                        key: Key('pendingAttachmentPreview.thumbnail.$i'),
                        file: files[i],
                        dimension: dimension,
                        selected: i == selectedIndex,
                        onTap: () => onSelect(i),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThumbnailTile extends StatelessWidget {
  const _ThumbnailTile({
    super.key,
    required this.file,
    required this.dimension,
    required this.selected,
    required this.onTap,
  });

  final PendingFile file;
  final double dimension;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final cacheWidth = math.max(
      1,
      (dimension * MediaQuery.devicePixelRatioOf(context)).round(),
    );
    final image = Image.memory(
      file.bytes,
      width: dimension,
      height: dimension,
      fit: BoxFit.cover,
      cacheWidth: cacheWidth,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => Center(
        child: Icon(
          Icons.broken_image_outlined,
          size: 20,
          color: colors.textMuted,
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: file.name,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ClipRRect(
          borderRadius: MvRadius.brMd,
          child: ColoredBox(
            color: colors.cardRaised,
            child: SizedBox.square(
              dimension: dimension,
              child: selected
                  ? image
                  : ColorFiltered(
                      colorFilter: _unselectedThumbnailColorFilter,
                      child: image,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
