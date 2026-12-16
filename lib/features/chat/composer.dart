// メッセージ入力欄。
//
// - 設定した送信キー（Enter / Ctrl+Enter / Shift+Enter）で送信（IME 変換中は送信しない）
// - 返信・編集のプレビューバー
// - 添付: ファイル選択 / ドラッグ＆ドロップ / クリップボードの画像を貼り付け（Ctrl+V）
// - @ で始まる入力でメンバーを補完（@user:server を挿入し、SDK がピルに変換する）

import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:pasteboard/pasteboard.dart';

import '../../app/app.dart';
import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_avatar.dart';
import '../../core/logging.dart';
import 'attachments.dart';
import 'chat_settings.dart';
import 'composer_state.dart';
import 'message_tile.dart';
import 'reactions.dart';

class PendingFile {
  PendingFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

class Composer extends ConsumerStatefulWidget {
  const Composer({
    super.key,
    required this.room,
    this.threadRootId,
    this.threadLastEventId,
    this.hint,
  });

  final Room room;
  final String? threadRootId;

  /// スレッド内の最新イベント（スレッド非対応クライアント向けの返信フォールバックに使う）。
  final String? Function()? threadLastEventId;
  final String? hint;

  @override
  ConsumerState<Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<Composer> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _pending = <PendingFile>[];
  bool _dragging = false;
  bool _sending = false;
  List<User> _mentionCandidates = const [];
  int _mentionIndex = 0;

  String get _key => composerKey(widget.room.id, widget.threadRootId);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateMentions);
    _focus.onKeyEvent = _onKey;
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // IME 変換中は変換確定 Enter や候補移動キーを横取りしない。
    final isComposing =
        _controller.value.isComposingRangeValid &&
        !_controller.value.composing.isCollapsed;
    if (isComposing) return KeyEventResult.ignored;

    final shift = HardwareKeyboard.instance.isShiftPressed;
    final ctrl =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final alt = HardwareKeyboard.instance.isAltPressed;

    if (_mentionCandidates.isNotEmpty) {
      if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
        setState(
          () => _mentionIndex = (_mentionIndex + 1) % _mentionCandidates.length,
        );
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
        setState(
          () => _mentionIndex =
              (_mentionIndex - 1 + _mentionCandidates.length) %
              _mentionCandidates.length,
        );
        return KeyEventResult.handled;
      }
      if (!shift &&
          !ctrl &&
          !alt &&
          (e.logicalKey == LogicalKeyboardKey.enter ||
              e.logicalKey == LogicalKeyboardKey.numpadEnter ||
              e.logicalKey == LogicalKeyboardKey.tab)) {
        _insertMention(_mentionCandidates[_mentionIndex]);
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.escape) {
        setState(() => _mentionCandidates = const []);
        return KeyEventResult.handled;
      }
    }

    final sendKeyMode =
        (ref.read(chatSettingsProvider).value ?? const ChatSettings())
            .sendKeyMode;
    if (matchesSendKeyEvent(
      event: e,
      mode: sendKeyMode,
      isComposing: isComposing,
      shift: shift,
      ctrl: ctrl,
      alt: alt,
    )) {
      if (e is KeyDownEvent) {
        unawaited(_send());
      }
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      final target = ref.read(composerTargetProvider(_key));
      if (!target.isEmpty) {
        _cancelTarget();
        return KeyEventResult.handled;
      }
    }
    if (ctrl && e.logicalKey == LogicalKeyboardKey.keyV) {
      unawaited(_pasteImage());
      // テキストの貼り付けは TextField に任せる。
      return KeyEventResult.ignored;
    }
    // 空の状態で ↑ を押すと、自分の最後のメッセージを編集する（Discord と同じ）。
    if (e.logicalKey == LogicalKeyboardKey.arrowUp &&
        _controller.text.isEmpty) {
      final last = _lastOwnMessage();
      if (last != null) {
        _startEdit(last);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Event? _lastOwnMessage() {
    final me = widget.room.client.userID;
    final last = widget.room.lastEvent;
    if (last != null &&
        last.senderId == me &&
        last.type == EventTypes.Message &&
        last.messageType == MessageTypes.Text &&
        !last.redacted) {
      return last;
    }
    return null;
  }

  void _startEdit(Event e) {
    ref.read(composerTargetProvider(_key).notifier).edit(e);
  }

  void _cancelTarget() {
    final wasEditing = ref.read(composerTargetProvider(_key)).editing != null;
    ref.read(composerTargetProvider(_key).notifier).clear();
    if (wasEditing) _controller.clear();
  }

  // ---- メンション補完 ----

  void _updateMentions() {
    final sel = _controller.selection;
    if (!sel.isValid || !sel.isCollapsed) {
      if (_mentionCandidates.isNotEmpty) {
        setState(() => _mentionCandidates = const []);
      }
      return;
    }
    final before = _controller.text.substring(0, sel.baseOffset);
    final m = RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(before);
    if (m == null) {
      if (_mentionCandidates.isNotEmpty) {
        setState(() => _mentionCandidates = const []);
      }
      return;
    }
    final q = m.group(1)!.toLowerCase();
    final users = widget.room
        .getParticipants()
        .where((u) => u.id != widget.room.client.userID)
        .where(
          (u) =>
              u.id.toLowerCase().contains(q) ||
              u.calcDisplayname().toLowerCase().contains(q),
        )
        .take(8)
        .toList();
    setState(() {
      _mentionCandidates = users;
      _mentionIndex = 0;
    });
  }

  void _insertMention(User user) {
    final sel = _controller.selection;
    final text = _controller.text;
    final before = text.substring(0, sel.baseOffset);
    final start = before.lastIndexOf('@');
    final inserted = '${user.id} ';
    final newText = text.replaceRange(start, sel.baseOffset, inserted);
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
    setState(() => _mentionCandidates = const []);
  }

  // ---- 添付 ----

  Future<void> _pickFiles() async {
    final l10n = context.l10n;
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: l10n.chatChooseAttachFile,
      );
      if (!mounted || files.isEmpty) return;
      for (final f in files) {
        try {
          final bytes = await f.readAsBytes();
          if (!mounted) return;
          _pending.add(PendingFile(f.name, bytes));
        } catch (e, s) {
          log('chat').warning('選択したファイルを読めません: ${f.name}', e, s);
          if (!mounted) return;
          rootMessengerKey.currentState?.showSnackBar(
            SnackBar(content: Text(l10n.chatFileReadFailed(f.name, '$e'))),
          );
        }
      }
      if (mounted) setState(() {});
    } catch (e, s) {
      log('chat').warning('ファイル選択に失敗しました', e, s);
      if (!mounted) return;
      rootMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(l10n.chatFilePickFailed('$e'))),
      );
    }
  }

  Future<void> _pasteImage() async {
    try {
      final image = await Pasteboard.image;
      if (image == null || image.isEmpty) return;
      setState(
        () => _pending.add(
          PendingFile(
            'pasted_${DateTime.now().millisecondsSinceEpoch}.png',
            image,
          ),
        ),
      );
    } catch (e) {
      log('chat').fine('クリップボードの画像を読めません: $e');
    }
  }

  Future<void> _onDrop(DropDoneDetails details) async {
    for (final f in details.files) {
      try {
        _pending.add(PendingFile(f.name, await f.readAsBytes()));
      } catch (e) {
        log('chat').warning('ドロップしたファイルを読めません: ${f.name}', e);
      }
    }
    if (mounted) setState(() => _dragging = false);
  }

  // ---- 送信 ----

  Future<void> _send() async {
    if (_sending) return;
    final l10n = context.l10n;
    final sendKey = _key;
    final rawText = _controller.text;
    final text = rawText.trim();
    final target = ref.read(composerTargetProvider(sendKey));
    if (text.isEmpty && _pending.isEmpty) return;

    final threadRoot = widget.threadRootId == null
        ? null
        : EventId(widget.threadRootId!);
    EventId? threadLast;
    if (threadRoot != null) {
      threadLast = EventId(widget.threadLastEventId?.call() ?? threadRoot);
    }

    setState(() => _sending = true);
    final files = List.of(_pending);
    _pending.clear();
    _controller.clear();
    ref.read(composerTargetProvider(sendKey).notifier).clear();

    var sentFiles = 0;
    var textSent = false;
    try {
      for (final f in files) {
        await widget.room.sendFileEvent(
          MatrixFile.fromMimeType(bytes: f.bytes, name: f.name),
          threadRootEventId: threadRoot,
          threadLastEventId: threadLast,
          shrinkImageMaxDimension: 1600,
        );
        sentFiles++;
      }
      if (text.isNotEmpty) {
        await widget.room.sendTextEvent(
          text,
          inReplyTo: target.replyTo,
          editEventId: target.editing?.eventId,
          threadRootEventId: threadRoot,
          threadLastEventId: threadLast,
        );
        textSent = true;
      }
    } catch (e, s) {
      log('chat').warning('送信に失敗しました', e, s);
      if (mounted && _key == sendKey) {
        final remainingFiles = files.sublist(sentFiles);
        final hasNewInput = _controller.text.isNotEmpty;
        final currentTarget = ref.read(composerTargetProvider(sendKey));
        final shouldRestoreText =
            !textSent &&
            text.isNotEmpty &&
            !hasNewInput &&
            currentTarget.isEmpty;
        if (shouldRestoreText && !target.isEmpty) {
          final notifier = ref.read(composerTargetProvider(sendKey).notifier);
          if (target.editing != null) {
            notifier.edit(target.editing!);
          } else if (target.replyTo != null) {
            notifier.reply(target.replyTo!);
          }
        }
        setState(() {
          if (remainingFiles.isNotEmpty) {
            _pending.insertAll(0, remainingFiles);
          }
          if (shouldRestoreText) {
            _controller.value = TextEditingValue(
              text: rawText,
              selection: TextSelection.collapsed(offset: rawText.length),
            );
          }
        });
      }
      rootMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(l10n.chatSendFailedWithError('$e'))),
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _focus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = ref.watch(composerTargetProvider(_key));
    final chatSettings =
        ref.watch(chatSettingsProvider).value ?? const ChatSettings();
    // 編集を始めたら本文を入力欄に入れる。
    ref.listen(composerTargetProvider(_key), (prev, next) {
      final e = next.editing;
      if (e != null && prev?.editing?.eventId != e.eventId) {
        final body = messageBodyOf(e);
        _controller.value = TextEditingValue(
          text: body,
          selection: TextSelection.collapsed(offset: body.length),
        );
      }
      if (!next.isEmpty) _focus.requestFocus();
    });

    final canSend = widget.room.canSendDefaultMessages;
    final l10n = context.l10n;
    final hint =
        widget.hint ??
        l10n.chatComposerHint(widget.room.getLocalizedDisplayname());

    final box = Container(
      decoration: BoxDecoration(
        color: context.mvColors.input,
        borderRadius: MvRadius.brXl,
        border: Border.all(
          color: _dragging
              ? context.mvColors.accentBright
              : context.mvColors.border,
          width: _dragging ? 1.5 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!target.isEmpty)
            _TargetBar(target: target, onCancel: _cancelTarget),
          if (_pending.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final f in List.of(_pending))
                    InputChip(
                      avatar: const Icon(Icons.attach_file, size: 16),
                      label: Text(
                        '${f.name}（${formatBytes(f.bytes.length)}）',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onDeleted: () => setState(() => _pending.remove(f)),
                      backgroundColor: context.mvColors.cardRaised,
                      side: BorderSide(color: context.mvColors.border),
                    ),
                ],
              ),
            ),
          TextField(
            key: const Key('composer.input'),
            controller: _controller,
            focusNode: _focus,
            enabled: canSend,
            minLines: 1,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            style: TextStyle(fontSize: 14, color: context.mvColors.text),
            decoration: InputDecoration(
              hintText: canSend
                  ? hint
                  : widget.room.encrypted &&
                        !widget.room.client.encryptionEnabled
                  ? l10n.chatCannotPostNoEncryption
                  : l10n.chatCannotPost,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: l10n.chatAttachFile,
                  onPressed: canSend ? _pickFiles : null,
                  icon: const Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 20,
                  ),
                ),
                IconButton(
                  tooltip: l10n.chatEmoji,
                  onPressed: canSend
                      ? () async {
                          final emoji = await pickEmoji(context);
                          if (emoji == null) return;
                          final sel = _controller.selection;
                          final pos = sel.isValid
                              ? sel.start
                              : _controller.text.length;
                          _controller.value = TextEditingValue(
                            text: _controller.text.replaceRange(
                              pos,
                              sel.isValid ? sel.end : pos,
                              emoji,
                            ),
                            selection: TextSelection.collapsed(
                              offset: pos + emoji.length,
                            ),
                          );
                          _focus.requestFocus();
                        }
                      : null,
                  icon: const Icon(Icons.emoji_emotions_outlined, size: 20),
                ),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: context.mvColors.cardRaised,
                    borderRadius: MvRadius.brPill,
                    border: Border.all(color: context.mvColors.border),
                  ),
                  child: Text('MD', style: context.mvText.handle),
                ),
                const Spacer(),
                Tooltip(
                  message: target.editing != null
                      ? l10n.chatSaveWithShortcut(
                          chatSettings.sendKeyMode.shortcutLabel,
                        )
                      : l10n.chatSendWithShortcut(
                          chatSettings.sendKeyMode.shortcutLabel,
                        ),
                  child: FilledButton.icon(
                    key: const Key('composer.send'),
                    onPressed: canSend && !_sending ? _send : null,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.send, size: 16),
                    label: Text(
                      target.editing != null ? l10n.commonSave : l10n.chatSend,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_mentionCandidates.isNotEmpty)
          _MentionList(
            users: _mentionCandidates,
            selected: _mentionIndex,
            onSelect: _insertMention,
          ),
        DropTarget(
          onDragEntered: (_) => setState(() => _dragging = true),
          onDragExited: (_) => setState(() => _dragging = false),
          onDragDone: (d) => unawaited(_onDrop(d)),
          child: box,
        ),
      ],
    );
  }
}

class _TargetBar extends StatelessWidget {
  const _TargetBar({required this.target, required this.onCancel});
  final ComposerTarget target;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final editing = target.editing != null;
    final e = (target.editing ?? target.replyTo)!;
    final who = e.senderFromMemoryOrFallback.calcDisplayname();
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: context.mvColors.accentSurface.withValues(alpha: 0.6),
        borderRadius: MvRadius.brPill,
        border: Border.all(
          color: context.mvColors.accent.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        children: [
          Icon(
            editing ? Icons.edit_outlined : Icons.reply,
            size: 14,
            color: context.mvColors.accentText,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              editing
                  ? context.l10n.chatEditingMessage
                  : context.l10n.chatReplyingTo(who),
              style: TextStyle(
                color: context.mvColors.accentText,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          InkWell(
            onTap: onCancel,
            customBorder: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                Icons.close,
                size: 14,
                color: context.mvColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MentionList extends StatelessWidget {
  const _MentionList({
    required this.users,
    required this.selected,
    required this.onSelect,
  });
  final List<User> users;
  final int selected;
  final ValueChanged<User> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(
      color: context.mvColors.cardRaised,
      borderRadius: MvRadius.brLg,
      border: Border.all(color: context.mvColors.border),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, u) in users.indexed)
          Material(
            color: i == selected ? context.mvColors.hover : Colors.transparent,
            borderRadius: MvRadius.brMd,
            child: InkWell(
              borderRadius: MvRadius.brMd,
              onTap: () => onSelect(u),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    MvAvatar(
                      name: u.calcDisplayname(),
                      seed: u.id,
                      mxc: u.avatarUrl,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Text(u.calcDisplayname(), style: context.mvText.user),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        u.id,
                        style: context.mvText.handle,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
