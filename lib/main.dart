import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'app/app.dart';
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

  runApp(ProviderScope(
    overrides: [clientProvider.overrideWithValue(manager.client)],
    child: const PlatformIntegration(child: MatrixVoiceApp()),
  ));
}
