// テーマ定義の JSON エンコード / デコードとファイル入出力。

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/generated/app_localizations.dart';
import 'mv_palette.dart';
import 'theme_ids.dart';

/// テーマファイル入出力のエラー種別。
enum ThemeFileErrorKind {
  readFailed,
  invalidJson,
  schemaMismatch,
  versionMismatch,
  missingToken,
  invalidColor,
  invalidName,
  invalidId,
  invalidStructure,
  writeFailed,
}

/// テーマのインポート結果。
@immutable
class ThemeImportResult {
  const ThemeImportResult.success(MvThemeDefinition this.definition)
    : errorKind = null,
      message = null;

  const ThemeImportResult.failure(
    ThemeFileErrorKind this.errorKind, [
    this.message,
  ]) : definition = null;

  final MvThemeDefinition? definition;
  final ThemeFileErrorKind? errorKind;
  final String? message;

  bool get isSuccess => definition != null;
}

/// テーマのエクスポート結果。
@immutable
class ThemeExportResult {
  const ThemeExportResult._({
    this.saved = false,
    this.canceled = false,
    this.errorKind,
    this.message,
  });

  const ThemeExportResult.success() : this._(saved: true);
  const ThemeExportResult.canceled() : this._(canceled: true);
  const ThemeExportResult.failure(ThemeFileErrorKind kind, [String? message])
    : this._(errorKind: kind, message: message);

  final bool saved;
  final bool canceled;
  final ThemeFileErrorKind? errorKind;
  final String? message;

  bool get isSuccess => saved;
}

/// テーマ定義を整形済み JSON 文字列へエンコードする。
String encodeThemeDefinition(MvThemeDefinition definition) =>
    '${const JsonEncoder.withIndent('  ').convert(definition.toJson())}\n';

/// JSON 文字列を検証してテーマ定義へデコードする。
ThemeImportResult decodeThemeDefinition(String source) {
  Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException catch (e) {
    return ThemeImportResult.failure(ThemeFileErrorKind.invalidJson, e.message);
  }
  if (decoded is! Map) {
    return const ThemeImportResult.failure(
      ThemeFileErrorKind.invalidStructure,
      'root must be a JSON object',
    );
  }
  final map = <String, Object?>{};
  for (final entry in decoded.entries) {
    if (entry.key is! String) {
      return const ThemeImportResult.failure(
        ThemeFileErrorKind.invalidStructure,
        'keys must be strings',
      );
    }
    map[entry.key as String] = entry.value;
  }
  try {
    return ThemeImportResult.success(MvThemeDefinition.fromJson(map));
  } on MvThemeValidationException catch (e) {
    return ThemeImportResult.failure(_mapValidationKind(e.kind), e.message);
  } on FormatException catch (e) {
    return ThemeImportResult.failure(
      ThemeFileErrorKind.invalidStructure,
      e.message,
    );
  }
}

ThemeFileErrorKind _mapValidationKind(MvThemeValidationKind kind) =>
    switch (kind) {
      MvThemeValidationKind.structure ||
      MvThemeValidationKind.palette => ThemeFileErrorKind.invalidStructure,
      MvThemeValidationKind.schema => ThemeFileErrorKind.schemaMismatch,
      MvThemeValidationKind.version => ThemeFileErrorKind.versionMismatch,
      MvThemeValidationKind.id => ThemeFileErrorKind.invalidId,
      MvThemeValidationKind.name => ThemeFileErrorKind.invalidName,
      MvThemeValidationKind.missingToken => ThemeFileErrorKind.missingToken,
      MvThemeValidationKind.invalidColor => ThemeFileErrorKind.invalidColor,
    };

/// ファイル名に使える安全な ID 部分へ正規化する。
String sanitizeThemeFileId(String id) {
  var s = id.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]+'), '-');
  s = s.replaceAll(RegExp(r'-+'), '-');
  while (s.isNotEmpty && (s.startsWith('-') || s.startsWith('.'))) {
    s = s.substring(1);
  }
  while (s.isNotEmpty && (s.endsWith('-') || s.endsWith('.'))) {
    s = s.substring(0, s.length - 1);
  }
  if (s.isEmpty) s = 'theme';
  if (s.length > mvThemeIdMaxLength) {
    s = s.substring(0, mvThemeIdMaxLength);
  }
  return s;
}

/// 書き出しファイル名（`niboshi-theme-<id>.json`）。
String themeFileName(String id) =>
    'niboshi-theme-${sanitizeThemeFileId(id)}.json';

/// 読み込み時に ID 衝突を解決したテーマ定義を返す。
MvThemeDefinition prepareImportedTheme(
  MvThemeDefinition definition,
  Iterable<String> existingIds,
) {
  final id = resolveImportedThemeId(definition.id, existingIds);
  return id == definition.id ? definition : definition.copyWith(id: id);
}

/// ファイルピッカーから読み取ったファイル。
@immutable
class ThemePickedFile {
  const ThemePickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// ファイル選択ダイアログの薄い抽象。テストで差し替えられるようにする。
abstract class ThemeFilePicker {
  Future<bool> saveFile({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  });

  Future<ThemePickedFile?> pickFile({String? dialogTitle});
}

/// `file_picker` を使う既定の実装。
class FilePickerThemeFilePicker implements ThemeFilePicker {
  const FilePickerThemeFilePicker();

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

  @override
  Future<ThemePickedFile?> pickFile({String? dialogTitle}) async {
    final files = await FilePicker.pickFiles(
      dialogTitle: dialogTitle,
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (files.isEmpty) return null;
    final file = files.first;
    final bytes = await file.readAsBytes();
    return ThemePickedFile(name: file.name, bytes: bytes);
  }
}

/// テーマの書き出し・読み込みサービス。
class ThemeFileService {
  const ThemeFileService({this.picker = const FilePickerThemeFilePicker()});

  final ThemeFilePicker picker;

  Future<ThemeExportResult> exportTheme(
    MvThemeDefinition definition, {
    required String dialogTitle,
    String? fileName,
  }) async {
    final name = fileName ?? themeFileName(definition.id);
    final bytes = Uint8List.fromList(
      utf8.encode(encodeThemeDefinition(definition)),
    );
    try {
      final saved = await picker.saveFile(
        dialogTitle: dialogTitle,
        fileName: name,
        bytes: bytes,
        mimeType: 'application/json',
      );
      return saved
          ? const ThemeExportResult.success()
          : const ThemeExportResult.canceled();
    } catch (e) {
      return ThemeExportResult.failure(ThemeFileErrorKind.writeFailed, '$e');
    }
  }

  /// ファイルを選択して読み込む。キャンセル時は null。
  Future<ThemeImportResult?> importTheme({String? dialogTitle}) async {
    ThemePickedFile? picked;
    try {
      picked = await picker.pickFile(dialogTitle: dialogTitle);
    } catch (e) {
      return ThemeImportResult.failure(ThemeFileErrorKind.readFailed, '$e');
    }
    if (picked == null) return null;
    String source;
    try {
      source = utf8.decode(picked.bytes);
    } on FormatException catch (e) {
      return ThemeImportResult.failure(
        ThemeFileErrorKind.invalidJson,
        e.message,
      );
    }
    return decodeThemeDefinition(source);
  }
}

/// UI で表示するエラーメッセージへ変換する。
String formatThemeFileError(AppLocalizations l10n, ThemeFileErrorKind kind) =>
    switch (kind) {
      ThemeFileErrorKind.readFailed => l10n.settingsThemeErrorReadFailed,
      ThemeFileErrorKind.invalidJson => l10n.settingsThemeErrorInvalidJson,
      ThemeFileErrorKind.schemaMismatch => l10n.settingsThemeErrorSchema,
      ThemeFileErrorKind.versionMismatch => l10n.settingsThemeErrorVersion,
      ThemeFileErrorKind.missingToken => l10n.settingsThemeErrorMissingToken,
      ThemeFileErrorKind.invalidColor => l10n.settingsThemeErrorInvalidColor,
      ThemeFileErrorKind.invalidName => l10n.settingsThemeErrorInvalidName,
      ThemeFileErrorKind.invalidId => l10n.settingsThemeErrorInvalidId,
      ThemeFileErrorKind.invalidStructure =>
        l10n.settingsThemeErrorInvalidStructure,
      ThemeFileErrorKind.writeFailed => l10n.settingsThemeErrorWriteFailed,
    };

final themeFileServiceProvider = Provider<ThemeFileService>(
  (ref) => const ThemeFileService(),
);
