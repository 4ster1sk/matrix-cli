import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'app/app.dart';
import 'app/nav_restore.dart';
import 'app/navigation.dart';
import 'core/client_manager.dart';
import 'core/logging.dart';
import 'platform/platform_init.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  setupLogging();

  // デスクトップでは sqflite の既定ファクトリを FFI にする
  // （画像キャッシュ flutter_cache_manager が sqflite を使うため）。
  if (!Platform.isAndroid) {
    ffi.sqfliteFfiInit();
    sqflite.databaseFactory = ffi.databaseFactoryFfi;
  }

  await initPlatformBeforeRun();
  final manager = await ClientManager.create();

  final container = ProviderContainer(
    overrides: [clientProvider.overrideWithValue(manager.client)],
  );

  // 前回開いていた場所を復元する。失敗しても起動は続ける。
  try {
    // DB の読み込みが固まっても起動できないままにならないよう打ち切る。
    final startup = await loadStartupNavLocation(
      manager.client,
      container.read(navLocationStoreProvider),
    ).timeout(
      const Duration(seconds: 3),
      onTimeout: () {
        log('navigation').warning(
          '前回の場所の読み込みが時間内に終わらないため、ホームで起動します',
        );
        return null;
      },
    );
    if (startup != null) {
      container.read(navProvider.notifier).restore(startup);
    }
  } catch (e, s) {
    log('navigation').warning('起動時の前回の場所の復元に失敗しました', e, s);
  }

  runApp(UncontrolledProviderScope(
    container: container,
    child: const PlatformIntegration(child: MatrixVoiceApp()),
  ));
}
