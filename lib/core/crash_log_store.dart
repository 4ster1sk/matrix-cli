// 保存済みクラッシュログの一覧・閲覧・削除・書き出し。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'crash_log_sanitizer.dart';

part 'crash_log_store.freezed.dart';

/// 読み込むクラッシュログのサイズ上限（2 MiB）。
const int maxCrashLogReadBytes = 2 * 1024 * 1024;

const String _crashLogsDirName = 'crash_logs';

@freezed
class CrashLogEntry with _$CrashLogEntry {
  const CrashLogEntry({
    required this.path,
    required this.fileName,
    required this.source,
    required this.timestamp,
    required this.sizeBytes,
  });

  final String path;
  final String fileName;
  final String source;
  final DateTime timestamp;
  final int sizeBytes;
}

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

final crashLogStoreProvider = Provider<CrashLogStore>((ref) => CrashLogStore());

class CrashLogStore {
  CrashLogStore({
    Future<Directory> Function()? supportDirectoryProvider,
    CrashLogFilePicker? filePicker,
    CrashLogDirectoryOpener? directoryOpener,
  }) : _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory,
       _filePicker = filePicker ?? const FilePickerCrashLogFilePicker(),
       _directoryOpener =
           directoryOpener ?? const UrlLauncherCrashLogDirectoryOpener();

  final Future<Directory> Function() _supportDirectoryProvider;
  final CrashLogFilePicker _filePicker;
  final CrashLogDirectoryOpener _directoryOpener;

  static final _fileNamePattern = RegExp(
    r'^crash_(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})_(\d{3})_([a-z]+)(?:_(\d+))?\.log$',
  );

  Future<Directory> _crashLogsDirectory() async {
    final support = await _supportDirectoryProvider();
    return Directory(p.join(support.path, _crashLogsDirName));
  }

  static bool _isCrashLogName(String name) => _fileNamePattern.hasMatch(name);

  static ({DateTime timestamp, String source, int seq}) _parseFileName(
    String name,
    DateTime fallback,
  ) {
    final match = _fileNamePattern.firstMatch(name);
    if (match == null) {
      return (timestamp: fallback, source: 'unknown', seq: 0);
    }
    final timestamp = DateTime.utc(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
      int.parse(match[4]!),
      int.parse(match[5]!),
      int.parse(match[6]!),
      int.parse(match[7]!),
    );
    return (
      timestamp: timestamp,
      source: match[8]!,
      seq: int.tryParse(match[9] ?? '') ?? 0,
    );
  }

  /// 保存済みログを新しい順に返す。`crash_*.log` のみ対象。
  Future<List<CrashLogEntry>> listLogs() async {
    final dir = await _crashLogsDirectory();
    if (!dir.existsSync()) return const [];
    final entries = <({CrashLogEntry entry, int seq})>[];
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!_isCrashLogName(name)) continue;
      try {
        final stat = entity.statSync();
        final parsed = _parseFileName(name, stat.modified);
        entries.add((
          entry: CrashLogEntry(
            path: entity.path,
            fileName: name,
            source: parsed.source,
            timestamp: parsed.timestamp,
            sizeBytes: stat.size,
          ),
          seq: parsed.seq,
        ));
      } on FileSystemException {
        // 走査中に消えたファイルは無視する。
      }
    }
    entries.sort((a, b) {
      final byTime = b.entry.timestamp.compareTo(a.entry.timestamp);
      if (byTime != 0) return byTime;
      final bySeq = b.seq.compareTo(a.seq);
      if (bySeq != 0) return bySeq;
      return b.entry.fileName.compareTo(a.entry.fileName);
    });
    return entries.map((e) => e.entry).toList();
  }

  /// ログ本文を読み込む。2 MiB を超える場合は拒否し、最終サニタイズを適用する。
  Future<String> readLog(CrashLogEntry entry) async {
    final type = FileSystemEntity.typeSync(entry.path, followLinks: false);
    if (type != FileSystemEntityType.file) {
      throw FileSystemException('クラッシュログが見つかりません', entry.path);
    }
    final file = File(entry.path);
    RandomAccessFile? raf;
    try {
      raf = file.openSync(mode: FileMode.read);
      final limit = maxCrashLogReadBytes + 1;
      final builder = BytesBuilder(copy: false);
      while (builder.length < limit) {
        final chunk = raf.readSync(limit - builder.length);
        if (chunk.isEmpty) break;
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (bytes.length > maxCrashLogReadBytes) {
        throw FileSystemException(
          'クラッシュログが大きすぎます（${bytes.length} bytes）',
          entry.path,
        );
      }
      final text = utf8.decode(bytes, allowMalformed: true);
      return CrashLogSanitizer.instance.sanitize(text);
    } finally {
      raf?.closeSync();
    }
  }

  /// 1 件削除する。`crash_*.log` 以外とシンボリックリンクは削除しない。
  Future<void> deleteLog(CrashLogEntry entry) async {
    final name = p.basename(entry.path);
    if (!_isCrashLogName(name)) return;
    final type = FileSystemEntity.typeSync(entry.path, followLinks: false);
    if (type != FileSystemEntityType.file) return;
    try {
      File(entry.path).deleteSync();
    } on FileSystemException {
      if (FileSystemEntity.typeSync(entry.path, followLinks: false) ==
          FileSystemEntityType.notFound) {
        return;
      }
      rethrow;
    }
  }

  /// `crash_*.log` のみすべて削除する。`.enabled` マーカーやその他のファイルは残す。
  Future<void> deleteAllLogs() async {
    final dir = await _crashLogsDirectory();
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!_isCrashLogName(name)) continue;
      try {
        entity.deleteSync();
      } on FileSystemException {
        // 走査中に消えていた場合は無視する。
      }
    }
  }

  /// ログをテキストファイルとして書き出す。書き出し前にも最終サニタイズを適用する。
  Future<bool> exportLog(
    CrashLogEntry entry, {
    required String dialogTitle,
  }) async {
    final sanitized = CrashLogSanitizer.instance.sanitize(await readLog(entry));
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
    final dir = await _crashLogsDirectory();
    if (!dir.existsSync()) return false;
    return _directoryOpener.openDirectory(dir);
  }
}
