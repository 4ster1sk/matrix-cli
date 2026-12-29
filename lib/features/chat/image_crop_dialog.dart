// 画像を切り抜いて添付するためのダイアログ。
//
// 文言・テーマ・ボタンはアプリ側で持ち、切り抜きエンジンとビューは
// sardry_image_tools の切り抜きコアに委譲する。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sardry_image_tools/sardry_image_tools.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import 'image_crop_controls.dart';
import 'image_crop_dialog_result.dart';
import 'image_crop_view.dart';

export 'image_crop_dialog_result.dart';

typedef ImageCropPrepare = Future<ImageCropPreview> Function(Uint8List bytes);
typedef ImageCropApply = Future<CroppedImage> Function(
  Uint8List bytes, {
  required CropRect rect,
  int quality,
});
const _formatLabels = {
  'image/jpeg': 'JPEG',
  'image/png': 'PNG',
  'image/webp': 'WebP',
};
const _gapH8 = SizedBox(height: 8);
const _gapH12 = SizedBox(height: 12);
const _loadingSpinner = SizedBox(
  width: 28,
  height: 28,
  child: CircularProgressIndicator(strokeWidth: 2.5),
);
const _applySpinner = SizedBox(
  width: 14,
  height: 14,
  child: CircularProgressIndicator(strokeWidth: 2),
);
Future<ImageCropDialogResult?> showImageCropDialog(
  BuildContext context, {
  required Uint8List bytes,
  required String name,
  CropRect? initialRect,
  bool canRevertOriginal = false,
  ImageCropPrepare? prepare,
  ImageCropApply? crop,
}) {
  // showDialog は内部の Navigator シム経由で pop を転送するため、
  // 連続 pop で下のルートまで閉じてしまうことがある。
  // showGeneralDialog でルートを直接 push し、二重 pop を防ぐ。
  return showGeneralDialog<ImageCropDialogResult>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: false,
    barrierColor: context.appColors.background.withValues(alpha: 0.72),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (context, animation, secondaryAnimation) => ImageCropDialog(
      bytes: bytes,
      name: name,
      initialRect: initialRect,
      canRevertOriginal: canRevertOriginal,
      prepare: prepare,
      crop: crop,
    ),
  );
}

class ImageCropDialog extends StatefulWidget {
  const ImageCropDialog({
    super.key,
    required this.bytes,
    required this.name,
    this.initialRect,
    this.canRevertOriginal = false,
    this.prepare,
    this.crop,
  });
  final Uint8List bytes;
  final String name;
  final CropRect? initialRect;
  final bool canRevertOriginal;
  final ImageCropPrepare? prepare;
  final ImageCropApply? crop;
  @override
  State<ImageCropDialog> createState() => _ImageCropDialogState();
}

class _ImageCropDialogState extends State<ImageCropDialog> {
  final FocusNode _dialogFocusNode = FocusNode(debugLabel: 'ImageCropDialog');
  ImageCropPreview? _preview;
  ImageCropController? _controller;
  bool _applying = false;
  bool _closing = false;
  Object? _error;
  bool get _canInteract {
    final route = ModalRoute.of(context);
    return mounted && !_closing && (route == null || route.isCurrent);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing) unawaited(_prepare());
    });
  }

  @override
  void dispose() {
    _dialogFocusNode.dispose();
    _controller?.dispose();
    super.dispose();
  }

  void _popResult(ImageCropDialogResult? result) {
    if (!_canInteract) return;
    _closing = true;
    Navigator.of(context).pop(result);
  }

  Future<void> _prepare() async {
    final ImageCropPrepare prepare = widget.prepare ?? prepareImageForCrop;
    try {
      final preview = await prepare(widget.bytes);
      if (!_canInteract) return;
      setState(() {
        _preview = preview;
        _controller?.dispose();
        _controller = ImageCropController(
          imageWidth: preview.imageWidth,
          imageHeight: preview.imageHeight,
          initialRect: widget.initialRect,
        );
      });
    } catch (e) {
      _popResult(ImageCropDialogFailed(e));
    }
  }

  void _cancel() {
    if (_applying) return;
    _popResult(null);
  }

  void _revertOriginal() {
    if (_applying) return;
    _popResult(const ImageCropDialogRevertOriginal());
  }

  Future<void> _apply() async {
    final controller = _controller;
    if (controller == null || _applying || _closing) return;
    setState(() {
      _applying = true;
      _error = null;
    });
    final rect = controller.rect;
    final ImageCropApply crop = widget.crop ?? cropImageBytes;
    try {
      final result = await crop(
        widget.bytes,
        rect: rect,
        quality: kDefaultJpegQuality,
      );
      if (!_canInteract) return;
      _popResult(ImageCropDialogApplied(image: result, rect: rect));
    } catch (e) {
      if (!_canInteract) return;
      setState(() {
        _error = e;
        _applying = false;
      });
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    // 長押しやリピートで連打扱いにならないよう KeyDownEvent だけを見る。
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _cancel();
      return KeyEventResult.handled;
    }
    // Enter はダイアログ自体にフォーカスがあるときだけ適用する。
    final primary = FocusManager.instance.primaryFocus;
    if (primary == _dialogFocusNode &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
      if (_controller != null && !_applying) unawaited(_apply());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _frame(
    BuildContext context, {
    required bool wide,
    required Widget child,
    double wideMaxHeight = 700.0,
  }) {
    final colors = context.appColors;
    if (!wide) {
      return Dialog.fullscreen(
        backgroundColor: colors.card,
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: child,
        ),
      );
    }
    final media = MediaQuery.sizeOf(context);
    final height = math.min(
      math.max(0.0, media.height - 48.0),
      math.min(media.height * 0.9, wideMaxHeight),
    );
    return Dialog(
      backgroundColor: colors.card,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      constraints: const BoxConstraints(maxWidth: 920),
      shape: RoundedRectangleBorder(
        borderRadius: MvRadius.brCard,
        side: BorderSide(color: colors.border),
      ),
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
  }

  Widget _header(
    BuildContext context, {
    required ImageCropPreview? preview,
    required VoidCallback? onClose,
  }) {
    final l10n = context.l10n;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.chatCropTitle, style: context.appText.section),
              if (preview != null) ...[
                const SizedBox(height: 2),
                Text(
                  l10n.chatCropSubtitle(
                    widget.name,
                    preview.imageWidth,
                    preview.imageHeight,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.appText.dim,
                ),
              ],
            ],
          ),
        ),
        IconButton(
          key: const Key('imageCrop.close'),
          tooltip: l10n.commonClose,
          onPressed: onClose,
          icon: const Icon(Icons.close, size: 18),
          color: context.appColors.textMuted,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _buildLoading(BuildContext context, {required bool wide}) {
    return _frame(
      context,
      wide: wide,
      wideMaxHeight: 320.0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, preview: null, onClose: _cancel),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _loadingSpinner,
                _gapH12,
                Text(context.l10n.chatCropLoading, style: context.appText.dim),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _canvas(BuildContext context, ImageCropPreview preview) {
    final colors = context.appColors;
    return IgnorePointer(
      ignoring: _applying,
      child: Container(
        decoration: BoxDecoration(
          color: colors.base,
          borderRadius: MvRadius.brLg,
          border: Border.all(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        padding: const EdgeInsets.all(8),
        child: ImageCropView(
          key: const Key('imageCrop.view'),
          previewBytes: preview.previewBytes,
          controller: _controller!,
        ),
      ),
    );
  }

  Widget _ratioBar() => IgnorePointer(
    ignoring: _applying,
    child: ExcludeFocus(
      excluding: _applying,
      child: CropRatioBar(controller: _controller!),
    ),
  );
  Widget _outputText(BuildContext context, String formatLabel) {
    final controller = _controller!;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Text(
        context.l10n.chatCropOutput(
          controller.outputWidth,
          controller.outputHeight,
          formatLabel,
        ),
        key: const Key('imageCrop.output'),
        style: context.appText.dim,
      ),
    );
  }

  Widget _errorText(BuildContext context, Object error) => Text(
    context.l10n.chatCropFailed('$error'),
    key: const Key('imageCrop.error'),
    style: context.appText.dim.copyWith(color: context.appColors.danger),
  );
  Widget _applyButton(BuildContext context) {
    final l10n = context.l10n;
    return FilledButton(
      key: const Key('imageCrop.apply'),
      onPressed: _applying ? null : () => unawaited(_apply()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_applying) ...[_applySpinner, const SizedBox(width: 8)],
          Text(l10n.chatCropApply),
        ],
      ),
    );
  }

  List<Widget> _secondaryButtons(BuildContext context) => [
    TextButton(
      key: const Key('imageCrop.cancel'),
      onPressed: _applying ? null : _cancel,
      child: Text(context.l10n.commonCancel),
    ),
    if (widget.canRevertOriginal)
      OutlinedButton(
        key: const Key('imageCrop.revertOriginal'),
        onPressed: _applying ? null : _revertOriginal,
        child: Text(context.l10n.chatCropRevertOriginal),
      ),
  ];
  Widget _wideFooter(
    BuildContext context,
    String formatLabel, {
    required bool wrap,
  }) {
    final output = _outputText(context, formatLabel);
    final buttons = [..._secondaryButtons(context), _applyButton(context)];
    if (wrap) {
      return Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [output, ...buttons],
      );
    }
    return Row(
      children: [
        Expanded(child: output),
        const SizedBox(width: 12),
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          buttons[i],
        ],
      ],
    );
  }

  Widget _compactSecondaryButtons(
    BuildContext context, {
    required bool stacked,
  }) {
    final buttons = _secondaryButtons(context);
    if (stacked || buttons.length == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            buttons[i],
          ],
        ],
      );
    }
    return Row(
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: buttons[i]),
        ],
      ],
    );
  }

  Widget _buildContent(
    BuildContext context,
    ImageCropPreview preview,
    bool wide,
  ) {
    final formatLabel = _formatLabels[preview.mimeType] ?? 'JPEG';
    return _frame(
      context,
      wide: wide,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final tight =
              constraints.maxHeight < (wide ? 420 : 520) || textScale > 1.4;
          final error = _error;
          final canvas = _canvas(context, preview);
          final canvasHeight = wide
              ? 220.0
              : math.max(140.0, math.min(260.0, constraints.maxHeight * 0.4));
          final canvasWidget = tight
              ? SizedBox(height: canvasHeight, child: canvas)
              : Expanded(child: canvas);
          final children = <Widget>[
            _header(
              context,
              preview: preview,
              onClose: _applying ? null : _cancel,
            ),
            if (wide) ...[_gapH12, _ratioBar(), _gapH12] else _gapH8,
            canvasWidget,
            if (wide)
              _gapH12
            else ...[
              const SizedBox(height: 10),
              _ratioBar(),
              _gapH8,
              _outputText(context, formatLabel),
            ],
            if (error != null) ...[
              if (!wide) const SizedBox(height: 4),
              _errorText(context, error),
              if (wide) _gapH8,
            ],
            if (wide)
              _wideFooter(context, formatLabel, wrap: tight)
            else ...[
              _gapH8,
              SizedBox(width: double.infinity, child: _applyButton(context)),
              const SizedBox(height: 6),
              _compactSecondaryButtons(context, stacked: textScale > 1.4),
            ],
          ];
          final column = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );
          return tight ? SingleChildScrollView(child: column) : column;
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final content = preview == null || _controller == null
        ? _buildLoading(context, wide: wide)
        : _buildContent(context, preview, wide);
    return PopScope(
      canPop: !_applying && !_closing,
      onPopInvokedWithResult: (didPop, result) => _closing = _closing || didPop,
      child: Focus(
        focusNode: _dialogFocusNode,
        autofocus: true,
        onKeyEvent: _onKeyEvent,
        child: content,
      ),
    );
  }
}
