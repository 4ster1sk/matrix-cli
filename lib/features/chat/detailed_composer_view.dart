// 詳細入力画面モード。
//
// - モバイル（幅 1000px 未満）では全画面、デスクトップでは半透明 scrim 上のモーダル。
// - 本文・カーソル・添付・返信/編集対象は通常コンポーザと共有する。
// - 送信成功時は自動で閉じ、失敗時は開いたまま編集を続けられる。

import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/l10n.dart';
import '../../app/responsive.dart';
import '../../app/theme.dart';
import '../../l10n/generated/app_localizations.dart';
import 'chat_settings.dart';
import 'composer_keyboard.dart';
import 'composer_state.dart';
import 'composer_ui_state.dart';
import 'mention_list.dart';
import 'pending_attachment_list.dart';
import 'reactions.dart';
import 'target_bar.dart';

/// 詳細入力画面のセッション。背面の Composer が破棄されたときに安全に閉じる。
class DetailedComposerSession {
  DetailedComposerSession._(this._navigator, this._route, this.closed);

  final NavigatorState _navigator;
  final Route<void> _route;

  /// 詳細入力画面が閉じられたときに完了する。
  final Future<void> closed;

  bool _closeRequested = false;

  /// 詳細入力画面を閉じる。既に閉じている・閉じる途中なら何もしない。
  void close() {
    if (_closeRequested) return;
    _closeRequested = true;
    if (!_route.isActive) return;
    _navigator.removeRoute(_route);
  }
}

/// 詳細入力画面を開く。閉じるまでに送信成功などで自動的に閉じることもある。
DetailedComposerSession showDetailedComposer(
  BuildContext context, {
  required Room room,
  required String composerKey,
  required TextEditingController controller,
  required bool canSend,
  required Future<bool> Function() onSend,
  required Future<void> Function() onPickFiles,
  required Future<void> Function() onPasteImage,
  required Future<void> Function(DropDoneDetails details) onDrop,
  required VoidCallback onCancelTarget,
  String? threadRootId,
  String? hint,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = PageRouteBuilder<void>(
    opaque: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 160),
    reverseTransitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, animation, secondaryAnimation) =>
        DetailedComposerView(
          room: room,
          composerKey: composerKey,
          controller: controller,
          canSend: canSend,
          onSend: onSend,
          onPickFiles: onPickFiles,
          onPasteImage: onPasteImage,
          onDrop: onDrop,
          onCancelTarget: onCancelTarget,
          threadRootId: threadRootId,
          hint: hint,
        ),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
  final closed = navigator.push<void>(route);
  return DetailedComposerSession._(navigator, route, closed);
}

class DetailedComposerView extends ConsumerStatefulWidget {
  const DetailedComposerView({
    super.key,
    required this.room,
    required this.composerKey,
    required this.controller,
    required this.canSend,
    required this.onSend,
    required this.onPickFiles,
    required this.onPasteImage,
    required this.onDrop,
    required this.onCancelTarget,
    this.threadRootId,
    this.hint,
  });

  final Room room;
  final String composerKey;
  final TextEditingController controller;
  final bool canSend;
  final Future<bool> Function() onSend;
  final Future<void> Function() onPickFiles;
  final Future<void> Function() onPasteImage;
  final Future<void> Function(DropDoneDetails details) onDrop;
  final VoidCallback onCancelTarget;
  final String? threadRootId;
  final String? hint;

  @override
  ConsumerState<DetailedComposerView> createState() =>
      _DetailedComposerViewState();
}

class _DetailedComposerViewState extends ConsumerState<DetailedComposerView> {
  final _focus = FocusNode();

  String get _key => widget.composerKey;

  ComposerUiController get _ui => ref.read(composerUiProvider(_key).notifier);

  @override
  void initState() {
    super.initState();
    _focus.onKeyEvent = _onKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final ui = ref.read(composerUiProvider(_key));
    final sendKeyMode =
        (ref.read(chatSettingsProvider).value ?? const ChatSettings())
            .sendKeyMode;
    return handleComposerKeyEvent(
      event: e,
      controller: widget.controller,
      sendKeyMode: sendKeyMode,
      mentionCandidates: ui.mentionCandidates,
      mentionIndex: ui.mentionIndex,
      onNextMention: _ui.nextMention,
      onPreviousMention: _ui.previousMention,
      onInsertMention: _insertMention,
      onClearMentionCandidates: _ui.clearMentionCandidates,
      onSend: () => unawaited(_handleSend()),
      onEscape: () {
        _close();
        return true;
      },
      onPasteImage: () => unawaited(widget.onPasteImage()),
    );
  }

  void _close() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    Navigator.of(context).pop();
  }

  Future<void> _handleSend() async {
    final sent = await widget.onSend();
    if (!mounted) return;
    if (sent) {
      _close();
    } else {
      _focus.requestFocus();
    }
  }

  Future<void> _pickEmoji() async {
    final emoji = await pickEmoji(context);
    if (!mounted || emoji == null) return;
    insertTextAtSelection(widget.controller, emoji);
    _focus.requestFocus();
  }

  void _insertMention(MentionCandidate candidate) {
    final inserted = insertMentionIntoController(widget.controller, candidate);
    _ui.clearMentionCandidates();
    if (inserted) _focus.requestFocus();
  }

  void _insertMentionTrigger() {
    final controller = widget.controller;
    final sel = controller.selection;
    final text = controller.text;
    final start = sel.isValid && sel.start >= 0 && sel.end <= text.length
        ? sel.start
        : text.length;
    final needsSpace =
        start > 0 && !RegExp(r'\s').hasMatch(text.substring(start - 1, start));
    insertTextAtSelection(controller, needsSpace ? ' @' : '@');
    _focus.requestFocus();
  }

  String _destination(AppLocalizations l10n) {
    if (widget.threadRootId != null) {
      return l10n.chatDetailedComposerDestinationThread;
    }
    final name = widget.room.getLocalizedDisplayname();
    if (widget.room.isDirectChat) {
      return l10n.chatDetailedComposerDestinationDirect(name);
    }
    return l10n.chatDetailedComposerDestinationRoom(name);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final target = ref.watch(composerTargetProvider(_key));
    final ui = ref.watch(composerUiProvider(_key));
    final chatSettings =
        ref.watch(chatSettingsProvider).value ?? const ChatSettings();
    ref.listen(composerTargetProvider(_key), (prev, next) {
      if (!next.isEmpty) _focus.requestFocus();
    });

    final panel = DropTarget(
      onDragEntered: (_) => _ui.setDragging(true),
      onDragExited: (_) => _ui.setDragging(false),
      onDragDone: (details) {
        _ui.setDragging(false);
        unawaited(widget.onDrop(details));
      },
      child: _buildPanel(
        context,
        target: target,
        ui: ui,
        chatSettings: chatSettings,
      ),
    );

    if (isCompactLayout(context)) {
      return Scaffold(
        backgroundColor: colors.base,
        resizeToAvoidBottomInset: true,
        body: SafeArea(child: panel),
      );
    }

    return ColoredBox(
      color: colors.background.withValues(alpha: 0.72),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 720,
            maxHeight: MediaQuery.sizeOf(context).height * 0.86,
          ),
          child: Material(
            key: const Key('detailedComposer.modal'),
            color: colors.card,
            elevation: 12,
            borderRadius: MvRadius.brCard,
            clipBehavior: Clip.antiAlias,
            child: panel,
          ),
        ),
      ),
    );
  }

  Widget _buildPanel(
    BuildContext context, {
    required ComposerTarget target,
    required ComposerUiState ui,
    required ChatSettings chatSettings,
  }) {
    final colors = context.appColors;
    final text = context.appText;
    final l10n = context.l10n;
    final editing = target.editing != null;
    final hint =
        widget.hint ??
        l10n.chatComposerHint(widget.room.getLocalizedDisplayname());
    final inputHint = widget.canSend
        ? hint
        : widget.room.encrypted && !widget.room.client.encryptionEnabled
        ? l10n.chatCannotPostNoEncryption
        : l10n.chatCannotPost;
    final canSubmit = widget.canSend && !ui.sending;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 6),
          child: Row(
            children: [
              IconButton(
                key: const Key('detailedComposer.close'),
                tooltip: l10n.chatDetailedComposerClose,
                onPressed: _close,
                icon: const Icon(Icons.close_fullscreen, size: 20),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  _destination(l10n),
                  style: text.section,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: editing
                    ? l10n.chatSaveWithShortcut(
                        chatSettings.sendKeyMode.shortcutLabel,
                      )
                    : l10n.chatSendWithShortcut(
                        chatSettings.sendKeyMode.shortcutLabel,
                      ),
                child: FilledButton.icon(
                  key: const Key('detailedComposer.send'),
                  onPressed: canSubmit ? _handleSend : null,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.send, size: 16),
                  label: Text(editing ? l10n.commonSave : l10n.chatSend),
                ),
              ),
            ],
          ),
        ),
        if (!target.isEmpty)
          TargetBar(target: target, onCancel: widget.onCancelTarget),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: ui.pending.isEmpty ? 1 : 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: colors.input,
                            borderRadius: MvRadius.brLg,
                            border: Border.all(
                              color: ui.dragging
                                  ? colors.accentBright
                                  : colors.border,
                              width: ui.dragging ? 1.5 : 1,
                            ),
                          ),
                          child: TextField(
                            key: const Key('detailedComposer.input'),
                            controller: widget.controller,
                            focusNode: _focus,
                            enabled: widget.canSend,
                            minLines: null,
                            maxLines: null,
                            expands: true,
                            textAlignVertical: TextAlignVertical.top,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            style: TextStyle(
                              fontSize: 14,
                              color: colors.text,
                              height: 1.5,
                            ),
                            decoration: InputDecoration(
                              hintText: inputHint,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.fromLTRB(
                                16,
                                14,
                                16,
                                12,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (ui.mentionCandidates.isNotEmpty)
                        Flexible(
                          fit: FlexFit.loose,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: SingleChildScrollView(
                              child: MentionList(
                                candidates: ui.mentionCandidates,
                                selected: ui.mentionIndex,
                                onSelect: _insertMention,
                              ),
                            ),
                          ),
                        ),
                      _buildToolbar(l10n),
                    ],
                  ),
                ),
                if (ui.pending.isNotEmpty)
                  Expanded(
                    flex: 2,
                    child: PendingAttachmentList(
                      files: ui.pending,
                      onRemove: _ui.removePending,
                      onReorder: _ui.reorderPending,
                      onAddAttachment: widget.canSend
                          ? widget.onPickFiles
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildToolbar(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.chatAttachFile,
            onPressed: widget.canSend ? widget.onPickFiles : null,
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
          ),
          IconButton(
            tooltip: l10n.chatEmoji,
            onPressed: widget.canSend ? _pickEmoji : null,
            icon: const Icon(Icons.emoji_emotions_outlined, size: 20),
          ),
          IconButton(
            tooltip: l10n.chatInsertMention,
            onPressed: widget.canSend ? _insertMentionTrigger : null,
            icon: const Icon(Icons.alternate_email, size: 20),
          ),
        ],
      ),
    );
  }
}
