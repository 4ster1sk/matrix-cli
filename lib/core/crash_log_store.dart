// 保存済みクラッシュログの一覧・閲覧・削除・書き出し。
//
// 一覧・閲覧・削除は sardry_crash_logger の CrashLogStore に委譲し、
// このアプリ固有のファイル保存ダイアログとフォルダオープンだけを足す。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sardry_crash_logger/sardry_crash_logger.dart' as crash_logger;
import 'package:url_launcher/url_launcher.dart';

export 'package:sardry_crash_logger/sardry_crash_logger.dart'
    show CrashLogEntry, maxCrashLogReadBytes;

/// ファイル保存ダイアログの薄い抽象。テストで差し替えられるようにする。
abstract class CrashLogFilePicker {
  Future<bool> saveFile({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  });
}

/// `file_picker` を使う既定の実装。
class FilePickerCrashLogFilePicker implements CrashLogFilePicker {
  const FilePickerCrashLogFilePicker();

  @override
  Future<bool> saveFile({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final saved = await FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
    );
    return saved != null;
  }
}

/// フォルダを開く処理の薄い抽象。
abstract class CrashLogDirectoryOpener {
  Future<bool> openDirectory(Directory directory);
}

/// `url_launcher` を使う既定の実装。
class UrlLauncherCrashLogDirectoryOpener implements CrashLogDirectoryOpener {
  const UrlLauncherCrashLogDirectoryOpener();

  @override
  Future<bool> openDirectory(Directory directory) => launchUrl(
    Uri.directory(directory.path),
    mode: LaunchMode.externalApplication,
  );
}

/// 保存済みログの操作に、アプリ固有の書き出し・フォルダオープンを追加したストア。
class CrashLogStore extends crash_logger.CrashLogStore {
  CrashLogStore({
    super.supportDirectoryProvider,
    CrashLogFilePicker? filePicker,
    CrashLogDirectoryOpener? directoryOpener,
  }) : _filePicker = filePicker ?? const FilePickerCrashLogFilePicker(),
       _directoryOpener =
           directoryOpener ?? const UrlLauncherCrashLogDirectoryOpener();

  final CrashLogFilePicker _filePicker;
  final CrashLogDirectoryOpener _directoryOpener;

  /// ログをテキストファイルとして書き出す。書き出し前にも最終サニタイズを適用する。
  Future<bool> exportLog(
    crash_logger.CrashLogEntry entry, {
    required String dialogTitle,
  }) async {
    final sanitized = crash_logger.CrashLogSanitizer.instance.sanitize(
      await readLog(entry),
    );
    final bytes = Uint8List.fromList(utf8.encode(sanitized));
    return _filePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: entry.fileName,
      bytes: bytes,
      mimeType: 'text/plain',
    );
  }

  /// クラッシュログの保存フォルダを開く。未作成なら何もせず false を返す。
  Future<bool> openDirectory() async {
    final dir = await resolveDirectory();
    if (!dir.existsSync()) return false;
    return _directoryOpener.openDirectory(dir);
  }
}

final crashLogStoreProvider = Provider<CrashLogStore>((ref) => CrashLogStore());
