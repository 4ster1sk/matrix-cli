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
import 'package:hotkey_manager/hotkey_manager.dart';

import '../../core/logging.dart';
import 'voice_controller.dart';

/// `altRight` のようなキー名と PhysicalKeyboardKey の相互変換。
abstract final class PttKeys {
  static String nameOf(PhysicalKeyboardKey key) {
    final words = (key.debugName ?? 'key${key.usbHidUsage}').split(RegExp(r'\s+'));
    return words.first.toLowerCase() + words.skip(1).map((w) => w[0].toUpperCase() + w.substring(1)).join();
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
    ((Platform.environment['XDG_SESSION_TYPE'] ?? '').toLowerCase() == 'wayland' ||
        (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty);

bool get globalPttSupported => (Platform.isWindows || Platform.isLinux) && !isWayland;

class PttService {
  PttService(this._controller);

  final VoiceController _controller;
  HotKey? _hotKey;
  PhysicalKeyboardKey? _key;
  bool _inAppHandlerAdded = false;
  bool _globalPressed = false;
  bool _localPressed = false;
  bool _disposed = false;
  int _configureGen = 0;

  /// [keyName] のキーを PTT に割り当てる。[enabled] が false なら解除する。
  Future<void> configure({required String keyName, required bool enabled}) async {
    final gen = ++_configureGen;
    await _unbind();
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

    if (globalPttSupported) {
      final hk = HotKey(key: key, scope: HotKeyScope.system);
      try {
        await hotKeyManager.register(
          hk,
          keyDownHandler: (_) => _setGlobal(true),
          keyUpHandler: (_) => _setGlobal(false),
        );
        if (_disposed || gen != _configureGen) {
          try {
            await hotKeyManager.unregister(hk);
          } catch (_) {}
          return;
        }
        _hotKey = hk;
      } catch (e) {
        log('ptt').warning('グローバルホットキーを登録できません。フォーカス時のみ動作します', e);
      }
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

  void _setGlobal(bool pressed) {
    _globalPressed = pressed;
    _apply();
  }

  void _apply() => _controller.setPttPressed(_globalPressed || _localPressed);

  Future<void> _unbind() async {
    if (_inAppHandlerAdded) {
      HardwareKeyboard.instance.removeHandler(_onKey);
      _inAppHandlerAdded = false;
    }
    final hk = _hotKey;
    _hotKey = null;
    _key = null;
    _globalPressed = false;
    _localPressed = false;
    if (hk != null) {
      try {
        await hotKeyManager.unregister(hk);
      } catch (_) {}
    }
  }

  Future<void> dispose() {
    _disposed = true;
    _configureGen++;
    return _unbind();
  }
}
