// ClientManager のファイルストレージディレクトリ初期化と MatrixSdkDatabase.storeFile の単体テスト。

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/core/client_manager.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  setUpAll(() {
    ffi.sqfliteFfiInit();
  });

  test('prepareFileStorageDir は files ディレクトリを作成し MatrixSdkDatabase.storeFile が成功する',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('mv_client_mgr_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    final filesDir = await ClientManager.prepareFileStorageDir(tmpDir);
    expect(filesDir.path, p.join(tmpDir.path, 'files'));
    expect(await filesDir.exists(), isTrue);

    final sqliteDb = await ffi.databaseFactoryFfi.openDatabase(
      p.join(tmpDir.path, 'test.sqlite'),
    );
    final sdkDb = await MatrixSdkDatabase.init(
      'test_db',
      database: sqliteDb,
      fileStorageLocation: filesDir.uri,
      deleteFilesAfterDuration: const Duration(days: 30),
    );
    addTearDown(() async {
      await sdkDb.close();
    });

    final uri = Uri(scheme: 'cache', host: 'file', path: 'Matrix Voice-1-12345');
    final payload = Uint8List.fromList([1, 2, 3, 4, 5]);

    await sdkDb.storeFile(
      uri,
      payload,
      DateTime.now().millisecondsSinceEpoch,
    );

    final loaded = await sdkDb.getFile(uri);
    expect(loaded, payload);

    final deleted = await sdkDb.deleteFile(uri);
    expect(deleted, isTrue);
    expect(await sdkDb.getFile(uri), isNull);
  });
}
