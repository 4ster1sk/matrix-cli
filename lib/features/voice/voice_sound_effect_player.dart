// 効果音の再生バックエンド。

import 'dart:async';

import 'package:flutter_soloud/flutter_soloud.dart';

import '../../core/logging.dart';
import 'voice_sound_effect.dart';

/// 効果音を再生するバックエンド。
///
/// 再生失敗は通話・配信処理を壊さないよう実装側で握りつぶしてログに残す。
abstract class VoiceSoundEffectPlayer {
  /// [effect] を [volume]（0.0〜1.0）で再生する。
  Future<void> play(VoiceSoundEffect effect, {required double volume});

  /// 保持している音源を解放する。
  Future<void> dispose();
}

/// 何も再生しない実装。テストや音声バックエンドが無い環境で使う。
class NoopVoiceSoundEffectPlayer implements VoiceSoundEffectPlayer {
  const NoopVoiceSoundEffectPlayer();

  @override
  Future<void> play(VoiceSoundEffect effect, {required double volume}) async {}

  @override
  Future<void> dispose() async {}
}

/// `flutter_soloud` を使う実装。
///
/// 初回再生時に遅延初期化し、全効果音のアセットをロードしてキャッシュする。
/// 初期化・ロード・再生の失敗はログに記録するだけで例外を投げない。
class SoLoudVoiceSoundEffectPlayer implements VoiceSoundEffectPlayer {
  Future<void>? _initialization;
  final Map<VoiceSoundEffect, AudioSource> _sources = {};
  bool _disposed = false;

  bool get _hasAllSources =>
      VoiceSoundEffect.values.every(_sources.containsKey);

  Future<void> _disposeLoadedSources() async {
    final sources = _sources.values.toList();
    _sources.clear();
    final soloud = SoLoud.instance;
    if (!soloud.isInitialized) return;
    for (final source in sources) {
      try {
        await soloud.disposeSource(source);
      } on Object catch (e) {
        log('voice').fine('効果音の解放をスキップ: $e');
      }
    }
  }

  Future<void> _ensureInitialized() async {
    final existing = _initialization;
    if (existing != null) {
      try {
        await existing;
      } on Object {
        if (identical(_initialization, existing)) _initialization = null;
        rethrow;
      }
      if (SoLoud.instance.isInitialized && _hasAllSources) return;
      // 外部要因でエンジンが停止したり音源が欠けたりした場合は作り直す。
      await _disposeLoadedSources();
      _initialization = null;
    } else if (!SoLoud.instance.isInitialized || !_hasAllSources) {
      await _disposeLoadedSources();
    }
    final future = _initialize();
    _initialization = future;
    try {
      await future;
    } on Object {
      if (identical(_initialization, future)) _initialization = null;
      rethrow;
    }
  }

  Future<void> _initialize() async {
    final soloud = SoLoud.instance;
    try {
      if (!soloud.isInitialized) {
        await soloud.init();
      }
      for (final effect in VoiceSoundEffect.values) {
        if (_disposed) break;
        _sources[effect] = await soloud.loadAsset(effect.assetPath);
      }
      if (_disposed) await _disposeLoadedSources();
    } on Object {
      await _disposeLoadedSources();
      rethrow;
    }
  }

  @override
  Future<void> play(VoiceSoundEffect effect, {required double volume}) async {
    if (_disposed || !volume.isFinite || volume <= 0) return;
    try {
      await _ensureInitialized();
      if (_disposed) return;
      final source = _sources[effect];
      if (source == null) return;
      SoLoud.instance.play(source, volume: volume.clamp(0.0, 1.0).toDouble());
    } on Object catch (e, st) {
      log('voice').warning('効果音の再生に失敗しました (${effect.name})', e, st);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final init = _initialization;
    if (init != null) {
      try {
        await init;
      } on Object {
        // 初期化に失敗していた場合は解放するものがない。
      }
    }
    await _disposeLoadedSources();
    _initialization = null;
  }
}
