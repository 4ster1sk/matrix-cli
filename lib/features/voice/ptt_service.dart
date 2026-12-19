// プッシュトゥトーク（PTT）のキー入力。
//
// - デスクトップ: hotkey_manager でグローバルホットキーを登録する（Windows / Linux X11）。
//   Linux の Wayland ではグローバルホットキーが使えないため、アプリにフォーカスが
//   あるときだけ動作する（HardwareKeyboard のハンドラーで受ける）。
// - どちらの経路でも VoiceController.setPttPressed() を呼ぶ（同じ値の連続呼び出しは無害）。
// - Android は画面上の PTT ボタンで操作する（このサービスは使わない）。

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hotkey_manager/hotkey_manager.dart';

import '../../core/logging.dart';
import 'voice_controller.dart';

/// `altRight` のようなキー名と PhysicalKeyboardKey の相互変換。
abstract final class PttKeys {
  static String nameOf(PhysicalKeyboardKey key) {
    final words = (key.debugName ?? 'key${key.usbHidUsage}').split(
      RegExp(r'\s+'),
    );
    return words.first.toLowerCase() +
        words.skip(1).map((w) => w[0].toUpperCase() + w.substring(1)).join();
  }

  static PhysicalKeyboardKey? fromName(String name) {
    for (final k in PhysicalKeyboardKey.knownPhysicalKeys) {
      if (nameOf(k) == name) return k;
    }
    return null;
  }

  /// 表示用（「Right Alt」など）。
  static String label(String name) {
    final key = fromName(name);
    if (key == null) return name;
    final words = (key.debugName ?? name).split(' ');
    // Flutter の debugName は「Alt Right」なので「Right Alt」に並べ替える。
    if (words.length == 2 && (words[1] == 'Left' || words[1] == 'Right')) {
      return '${words[1]} ${words[0]}';
    }
    return key.debugName ?? name;
  }
}

/// Wayland セッションかどうか（グローバルホットキーが使えない）。
bool get isWayland =>
    Platform.isLinux &&
    ((Platform.environment['XDG_SESSION_TYPE'] ?? '').toLowerCase() ==
            'wayland' ||
        (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty);

bool get globalPttSupported =>
    (Platform.isWindows || Platform.isLinux) && !isWayland;

typedef HotKeyRegisterFn = Future<void> Function(
  HotKey hotKey, {
  HotKeyHandler? keyDownHandler,
  HotKeyHandler? keyUpHandler,
});
typedef HotKeyUnregisterFn = Future<void> Function(HotKey hotKey);

class PttService with WidgetsBindingObserver {
  PttService(
    this._controller, {
    @visibleForTesting bool? globalSupported,
    @visibleForTesting HotKeyRegisterFn? registerHotKey,
    @visibleForTesting HotKeyUnregisterFn? unregisterHotKey,
  }) : _globalSupported = globalSupported ?? globalPttSupported,
       _registerHotKey = registerHotKey ?? hotKeyManager.register,
       _unregisterHotKey = unregisterHotKey ?? hotKeyManager.unregister;

  final VoiceController _controller;
  final bool _globalSupported;
  final HotKeyRegisterFn _registerHotKey;
  final HotKeyUnregisterFn _unregisterHotKey;
  HotKey? _hotKey;
  PhysicalKeyboardKey? _key;
  bool _inAppHandlerAdded = false;
  bool _observerAdded = false;
  bool _globalPressed = false;
  bool _localPressed = false;
  bool _disposed = false;
  int _configureGen = 0;
  Future<void> _opChain = Future<void>.value();

  /// [keyName] のキーを PTT に割り当てる。[enabled] が false なら解除する。
  Future<void> configure({required String keyName, required bool enabled}) {
    final gen = ++_configureGen;
    _detachLocalAndResetPressed();
    final op = _opChain.then(
      (_) => _configureSerialized(gen: gen, keyName: keyName, enabled: enabled),
    );
    _opChain = op.catchError((Object _) {});
    return op;
  }

  Future<void> _configureSerialized({
    required int gen,
    required String keyName,
    required bool enabled,
  }) async {
    await _unregisterActiveHotKey();
    if (_disposed || gen != _configureGen) return;
    if (!enabled || Platform.isAndroid) return;
    final key = PttKeys.fromName(keyName);
    if (key == null) {
      log('ptt').warning('PTT のキーが不明です: $keyName');
      return;
    }
    _key = key;

    // アプリにフォーカスがあるときの経路（Wayland でも動く）。
    HardwareKeyboard.instance.addHandler(_onKey);
    _inAppHandlerAdded = true;
    WidgetsBinding.instance.addObserver(this);
    _observerAdded = true;

    if (_globalSupported) {
      final hk = HotKey(key: key, scope: HotKeyScope.system);
      try {
        await _registerHotKey(
          hk,
          keyDownHandler: (_) => _setGlobal(true, gen),
          keyUpHandler: (_) => _setGlobal(false, gen),
        );
        if (_disposed || gen != _configureGen) {
          try {
            await _unregisterHotKey(hk);
          } catch (_) {}
          return;
        }
        _hotKey = hk;
      } catch (e) {
        log('ptt').warning('グローバルホットキーを登録できません。フォーカス時のみ動作します', e);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // アプリが非アクティブになると KeyUpEvent が届かないため、ローカル押下状態を解除する。
    if (state != AppLifecycleState.resumed && _localPressed) {
      _localPressed = false;
      _apply();
    }
  }

  bool _onKey(KeyEvent e) {
    if (e.physicalKey != _key) return false;
    if (e is KeyDownEvent || e is KeyRepeatEvent) {
      _localPressed = true;
    } else if (e is KeyUpEvent) {
      _localPressed = false;
    }
    _apply();
    // テキスト入力の邪魔をしないよう、修飾キー以外は消費しない。
    return false;
  }

  void _setGlobal(bool pressed, int gen) {
    if (_disposed || gen != _configureGen) return;
    _globalPressed = pressed;
    _apply();
  }

  void _apply() => _controller.setPttPressed(_globalPressed || _localPressed);

  void _detachLocalAndResetPressed() {
    if (_inAppHandlerAdded) {
      HardwareKeyboard.instance.removeHandler(_onKey);
      _inAppHandlerAdded = false;
    }
    if (_observerAdded) {
      WidgetsBinding.instance.removeObserver(this);
      _observerAdded = false;
    }
    _key = null;
    final wasPressed = _globalPressed || _localPressed;
    _globalPressed = false;
    _localPressed = false;
    if (wasPressed) _apply();
  }

  Future<void> _unregisterActiveHotKey() async {
    final hk = _hotKey;
    _hotKey = null;
    if (hk != null) {
      try {
        await _unregisterHotKey(hk);
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _configureGen++;
    _detachLocalAndResetPressed();
    await _unregisterActiveHotKey();
  }
}
