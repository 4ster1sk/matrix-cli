// 画面共有ピッカーのローカル UI 状態を管理するコントローラー。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../broadcast_settings.dart';
import '../voice_controller.dart';
import '../voice_models.dart';
import '../voice_providers.dart';
import 'screen_share_picker_state.dart';

class ScreenSharePickerController extends Notifier<ScreenSharePickerState> {
  late VoiceController _controller;

  /// 古い取得結果が新しい結果を上書きしないための世代番号。
  int _loadToken = 0;

  /// 事前取得（OS ポータル）中に解像度・音声設定が変更された場合に旧設定トラックを
  /// 破棄するための世代番号。
  int _prepareToken = 0;

  /// dispose 時に破棄すべき事前取得済みトラック。
  ///
  /// [state] の [NativeScreenShareState.ready] と同期して管理する。
  PreparedScreenShare? _ownedPrepared;

  @override
  ScreenSharePickerState build() {
    _controller = ref.read(voiceControllerProvider);
    ref.onDispose(() {
      final prepared = _ownedPrepared;
      _ownedPrepared = null;
      if (prepared != null) {
        unawaited(_controller.discardPreparedScreenShare(prepared));
      }
    });
    // Wayland（OS ネイティブポータル）では Flutter 側でソース列挙を行わない。
    if (ref.read(voiceScreenShareNativePickerProvider)) {
      return const ScreenSharePickerState(
        sourcesState: ScreenShareSourcesState.ready([]),
        nativeState: NativeScreenShareState.idle(),
      );
    }
    unawaited(_load(initial: true));
    return const ScreenSharePickerState(
      sourcesState: ScreenShareSourcesState.loading(),
      nativeState: NativeScreenShareState.idle(),
    );
  }

  void _setNativeState(NativeScreenShareState next) {
    _ownedPrepared = next.prepared;
    state = state.copyWith(nativeState: next);
  }

  /// キャプチャ元一覧を読み込む。
  Future<void> load() => _load(initial: false);

  Future<void> _load({required bool initial}) async {
    final token = ++_loadToken;
    // 初回は build 中に呼ばれるので、まだ状態を読まずに読み込みだけ始める。
    if (!initial) {
      state = state.copyWith(
        sourcesState: const ScreenShareSourcesState.loading(),
      );
    }
    try {
      final sources = await ref
          .read(voiceControllerProvider)
          .listScreenShareSources();
      if (!ref.mounted || token != _loadToken) return;
      final selected = state.selected;
      state = state.copyWith(
        sourcesState: ScreenShareSourcesState.ready(sources),
        // 再読み込みで閉じられたソースは選択を解除する。残っていれば維持する。
        selected: selected == null ? null : _sourceById(sources, selected.id),
      );
    } on Object catch (e) {
      if (!ref.mounted || token != _loadToken) return;
      state = state.copyWith(
        sourcesState: ScreenShareSourcesState.failed(e),
        // 取得に失敗したら、以前の選択を残さない（開始ボタンも無効になる）。
        selected: null,
      );
    }
  }

  static VoiceScreenShareSource? _sourceById(
    List<VoiceScreenShareSource> sources,
    String id,
  ) {
    for (final source in sources) {
      if (source.id == id) return source;
    }
    return null;
  }

  /// 表示中のタブを切り替える。
  void selectTab(bool windows) {
    if (state.windowsTab == windows) return;
    state = state.copyWith(
      windowsTab: windows,
      // 表示していないタブの選択を持ち越さない。
      selected: null,
    );
  }

  /// キャプチャ元を選択する。
  void selectSource(VoiceScreenShareSource source) {
    state = state.copyWith(selected: source);
  }

  /// OS のネイティブポータルを開いて画面共有トラックを事前取得する。
  Future<void> selectNativeScreen() async {
    if (state.nativeState.isPreparing) return;
    final previous = state.nativeState.prepared;
    _setNativeState(const NativeScreenShareState.preparing());
    if (previous != null) {
      await _controller.discardPreparedScreenShare(previous);
      if (!ref.mounted) return;
    }
    final token = ++_prepareToken;
    final initialSettings =
        ref.read(broadcastSettingsProvider).value ?? const BroadcastSettings();
    try {
      final prepared = await _controller.prepareScreenShare();
      final currentSettings =
          ref.read(broadcastSettingsProvider).value ??
          const BroadcastSettings();
      final stale =
          token != _prepareToken ||
          currentSettings.screenShareResolution !=
              initialSettings.screenShareResolution ||
          currentSettings.screenShareAudioEnabled !=
              initialSettings.screenShareAudioEnabled;
      if (!ref.mounted || stale) {
        await _controller.discardPreparedScreenShare(prepared);
        if (ref.mounted) {
          _setNativeState(const NativeScreenShareState.idle());
        }
        return;
      }
      // プレビュー表示中に OS 側で共有が終了されたら選択を解除する。
      try {
        final mediaTrack = prepared.videoTrack.mediaStreamTrack;
        final prevEnded = mediaTrack.onEnded;
        mediaTrack.onEnded = () {
          prevEnded?.call();
          if (!ref.mounted) return;
          final native = state.nativeState;
          if (native is! NativeScreenShareReady ||
              !identical(native.prepared, prepared)) {
            return;
          }
          _setNativeState(const NativeScreenShareState.idle());
          unawaited(_controller.discardPreparedScreenShare(prepared));
        };
      } on Object {
        // 終了検知が使えない環境でも共有自体は続行できる。
      }
      _setNativeState(NativeScreenShareState.ready(prepared));
    } on Object catch (e) {
      if (!ref.mounted) return;
      _setNativeState(
        token == _prepareToken
            ? NativeScreenShareState.failed(e)
            : const NativeScreenShareState.idle(),
      );
    }
  }

  /// 配信設定を更新する。
  ///
  /// [invalidatesPrepared] が true のとき（解像度・システム音声の変更）は
  /// 事前取得済みトラックを破棄する。
  void updateBroadcastSettings(
    BroadcastSettings Function(BroadcastSettings) change, {
    bool invalidatesPrepared = false,
  }) {
    unawaited(ref.read(broadcastSettingsProvider.notifier).change(change));
    // 解像度・システム音声はキャプチャ開始時の制約のため、事前取得中または
    // 事前取得後に変更された場合は旧設定のキャプチャを無効化・破棄する。
    if (invalidatesPrepared) {
      ++_prepareToken;
      final native = state.nativeState;
      if (native is NativeScreenShareReady) {
        _setNativeState(const NativeScreenShareState.idle());
        unawaited(_controller.discardPreparedScreenShare(native.prepared));
      }
    }
  }

  /// スライダーのドラッグ中の表示用 FPS を更新する。
  void setDraggingFps(double? value) {
    state = state.copyWith(draggingFps: value);
  }

  /// スライダーのドラッグ中の表示用ビットレートを更新する。
  void setDraggingBitrate(double? value) {
    state = state.copyWith(draggingBitrate: value);
  }

  /// FPS スライダーの操作確定を設定へ保存する。
  void commitFps(int next) {
    state = state.copyWith(draggingFps: null);
    updateBroadcastSettings((s) => s.copyWith(screenShareFps: next));
  }

  /// ビットレートスライダーの操作確定を設定へ保存する。
  void commitBitrate(int next) {
    state = state.copyWith(draggingBitrate: null);
    updateBroadcastSettings((s) => s.copyWith(screenShareBitrateKbps: next));
  }

  /// 呼び出し側へ所有権を渡すため、事前取得済みトラックを破棄対象から外す。
  void releasePrepared(PreparedScreenShare prepared) {
    final native = state.nativeState;
    if (native is NativeScreenShareReady &&
        identical(native.prepared, prepared)) {
      _setNativeState(const NativeScreenShareState.idle());
    }
  }
}

final screenSharePickerControllerProvider =
    NotifierProvider.autoDispose<
      ScreenSharePickerController,
      ScreenSharePickerState
    >(ScreenSharePickerController.new);
