// 添付画像プレビューの純粋ロジックと表示ポリシー。

import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:material_ui/material_ui.dart' show Matrix4;

import 'pending_attachment_strip.dart' show isPreviewableImageName;
import 'pending_file.dart';

/// ズーム状態に応じた下部サムネイルストリップの表示ポリシー。
enum PreviewThumbnailZoomBehavior {
  /// 1.0x を超えたら非表示にし、1.0x に戻ったら再表示する。
  reshowAtMinZoom,

  /// 1.0x を超えたら非表示にし、1.0x に戻ってもページ切替まで非表示のままにする。
  keepHiddenUntilPageChange,
}

/// 下部サムネイルストリップの既定の表示ポリシー。
const kDefaultPreviewThumbnailZoomBehavior =
    PreviewThumbnailZoomBehavior.keepHiddenUntilPageChange;

/// プレビューの最小倍率（等倍）。
const double kPreviewMinScale = 1.0;

/// プレビューの最大倍率。
const double kPreviewMaxScale = 8.0;

/// ダブルタップで拡大する倍率。
const double kPreviewDoubleTapScale = 3.0;

/// ダブルタップ後の上下スワイプ 1 px あたりの倍率変化量。
const double kDoubleTapSwipePixelsPerScale = 75.0;

/// 等倍との比較に使う丸め誤差の許容値。
const double kPreviewZoomEpsilon = 0.01;

/// 現在の倍率 [scale] が等倍より拡大されているか。
bool isPreviewZoomed(double scale, {double minScale = kPreviewMinScale}) =>
    scale > minScale + kPreviewZoomEpsilon;

/// ズーム状態とタップによるクローム表示状態から上部バーの表示状態を返す。
bool nextTopBarVisibility({
  required bool isZoomed,
  required bool chromeVisible,
}) => !isZoomed && chromeVisible;

/// ズーム状態の変化に応じた下部サムネイルストリップの次回表示状態を返す。
bool nextThumbnailStripVisibility({
  required bool currentlyVisible,
  required bool isZoomed,
  required PreviewThumbnailZoomBehavior behavior,
}) {
  if (isZoomed) return false;
  return switch (behavior) {
    PreviewThumbnailZoomBehavior.reshowAtMinZoom => true,
    PreviewThumbnailZoomBehavior.keepHiddenUntilPageChange => currentlyVisible,
  };
}

/// [files] からプレビュー可能な画像だけを元順序で抽出する。
List<PendingFile> extractPreviewableImages(List<PendingFile> files) => [
  for (final file in files)
    if (isPreviewableImageName(file.name)) file,
];

/// [images] 内の [target]（同一インスタンス）の位置を返す。見つからなければ 0。
int indexOfPendingFile(List<PendingFile> images, PendingFile target) {
  final index = images.indexWhere((file) => identical(file, target));
  return index >= 0 ? index : 0;
}

/// 現在位置 [currentIndex] の添付を削除したあとの次に表示するインデックス。
///
/// 残りが 0 件なら `null` を返す。
int? nextPreviewIndexAfterRemoval({
  required int currentIndex,
  required int remainingCount,
}) {
  if (remainingCount <= 0) return null;
  if (currentIndex < 0) return 0;
  if (currentIndex >= remainingCount) return remainingCount - 1;
  return currentIndex;
}

/// ダブルタップ後の上下スワイプ量 [deltaDy] から次の倍率を算出する。
double computeDoubleTapSwipeScale({
  required double startScale,
  required double deltaDy,
  double minScale = kPreviewMinScale,
  double maxScale = kPreviewMaxScale,
}) {
  final next = startScale + deltaDy / kDoubleTapSwipePixelsPerScale;
  return next.clamp(minScale, maxScale);
}

/// 現在の変換行列 [current] を、[focalPoint] を不動点として [targetScale] へ
/// 拡大・縮小した変換行列を返す。
///
/// ビューポート境界からはみ出さないよう平行移動をクランプする。
/// 等倍付近に戻った場合は単位行列を返す。
Matrix4 computeClampedZoomMatrix({
  required Matrix4 current,
  required Offset focalPoint,
  required Size viewportSize,
  required double targetScale,
  double minScale = kPreviewMinScale,
  double maxScale = kPreviewMaxScale,
}) {
  if (targetScale.isNaN || targetScale <= minScale + 1e-3) {
    return Matrix4.identity();
  }
  final newScale = targetScale.clamp(minScale, maxScale);
  final oldScale = current.getMaxScaleOnAxis();
  final safeOldScale = oldScale <= 0 ? minScale : oldScale;
  final oldTx = current.storage[12];
  final oldTy = current.storage[13];
  final sceneX = (focalPoint.dx - oldTx) / safeOldScale;
  final sceneY = (focalPoint.dy - oldTy) / safeOldScale;
  var tx = focalPoint.dx - sceneX * newScale;
  var ty = focalPoint.dy - sceneY * newScale;

  if (viewportSize.width > 0) {
    final minTx = viewportSize.width * (1.0 - newScale);
    tx = tx.clamp(math.min(minTx, 0.0), 0.0);
  }
  if (viewportSize.height > 0) {
    final minTy = viewportSize.height * (1.0 - newScale);
    ty = ty.clamp(math.min(minTy, 0.0), 0.0);
  }
  return Matrix4.diagonal3Values(newScale, newScale, 1.0)
    ..setTranslationRaw(tx, ty, 0.0);
}

/// 現在の倍率を維持したまま [delta] だけ平行移動した変換行列を返す。
///
/// ビューポート境界からはみ出さないよう平行移動をクランプする。
Matrix4 computeClampedTranslateMatrix({
  required Matrix4 current,
  required Offset delta,
  required Size viewportSize,
  double minScale = kPreviewMinScale,
}) {
  final scale = current.getMaxScaleOnAxis();
  if (scale <= minScale + 1e-3) return Matrix4.identity();
  var tx = current.storage[12] + delta.dx;
  var ty = current.storage[13] + delta.dy;
  if (viewportSize.width > 0) {
    final minTx = viewportSize.width * (1.0 - scale);
    tx = tx.clamp(math.min(minTx, 0.0), 0.0);
  }
  if (viewportSize.height > 0) {
    final minTy = viewportSize.height * (1.0 - scale);
    ty = ty.clamp(math.min(minTy, 0.0), 0.0);
  }
  return Matrix4.diagonal3Values(scale, scale, 1.0)
    ..setTranslationRaw(tx, ty, 0.0);
}

/// ページ送りスワイプを許可してよい状態か。
bool canSwipePreviewPage({
  required bool isDoubleTap,
  required double scale,
  required int pointersCount,
}) => !isDoubleTap && !isPreviewZoomed(scale) && pointersCount <= 1;

/// 上下スワイプクローズ進捗（0.0〜1.0）に応じた背景の不透明度を返す。
double previewDismissBackdropOpacity(double progress) =>
    1.0 - progress.clamp(0.0, 1.0);
