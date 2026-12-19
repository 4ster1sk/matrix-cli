// カスタム絵文字画像のディスクキャッシュ。

import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/lazy_cache_file_system.dart';
import '../../core/logging.dart';

const _cacheKey = 'sardryCustomEmojis';
const _stalePeriod = Duration(days: 30);
const _maxNrOfCacheObjects = 500;

BaseCacheManager _createCacheManager() => CacheManager(
  Config(
    _cacheKey,
    stalePeriod: _stalePeriod,
    maxNrOfCacheObjects: _maxNrOfCacheObjects,
    fileSystem: LazyCacheFileSystem(_cacheKey),
  ),
);

Future<void> _deleteCacheDirectoryDefault() async {
  final baseDir = await getTemporaryDirectory();
  final directory = Directory(p.join(baseDir.path, _cacheKey));
  if (await directory.exists()) {
    await directory.delete(recursive: true);
  }
}

/// カスタム絵文字画像の専用キャッシュ。
class CustomEmojiCache {
  CustomEmojiCache({
    BaseCacheManager Function()? cacheManagerFactory,
    Future<void> Function()? deleteCacheDirectory,
  }) : _cacheManagerFactory = cacheManagerFactory ?? _createCacheManager,
       _deleteCacheDirectory =
           deleteCacheDirectory ?? _deleteCacheDirectoryDefault;

  static CustomEmojiCache instance = CustomEmojiCache();

  final BaseCacheManager Function() _cacheManagerFactory;
  final Future<void> Function() _deleteCacheDirectory;

  BaseCacheManager? _cacheManager;
  BaseCacheManager get manager => _cacheManager ??= _cacheManagerFactory();

  /// キャッシュを空にしてマネージャを破棄する（ログアウト時など）。
  Future<void> clear() async {
    final manager = _cacheManager;
    if (manager == null) return;
    _cacheManager = null;

    try {
      await manager.emptyCache();
    } catch (e, s) {
      log('chat').warning('カスタム絵文字キャッシュの管理情報を消去できません', e, s);
      try {
        await manager.dispose();
      } catch (e, s) {
        log('chat').warning('カスタム絵文字キャッシュを破棄できません', e, s);
      }
      try {
        // 管理情報が残っていても画像ファイルごと確実に消す。
        await _deleteCacheDirectory();
      } catch (e, s) {
        log('chat').warning('カスタム絵文字キャッシュのディレクトリを消去できません', e, s);
      }
      return;
    }

    try {
      await manager.dispose();
    } catch (e, s) {
      log('chat').warning('カスタム絵文字キャッシュを破棄できません', e, s);
    }
  }
}

/// カスタム絵文字キャッシュを消去する（ログアウト時やテスト用）。
Future<void> clearCustomEmojiCache() => CustomEmojiCache.instance.clear();

/// テスト用にシングルトンを元の状態へ戻す。
@visibleForTesting
void resetCustomEmojiCacheForTest() {
  CustomEmojiCache.instance = CustomEmojiCache();
}
