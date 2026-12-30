// アプリ固有のクラッシュログ設定（Matrix の機密情報パターン・ロガー設定）。

import 'package:sardry_crash_logger/sardry_crash_logger.dart';

import '../features/update/build_info.dart';
import 'app_config.dart';

/// Matrix のアクセストークンなど既知の接頭辞を持つトークン。
final RegExp matrixTokenPattern = RegExp(
  r'\b(?:syt|syr|syg|mat|mar|mda|mct)_[A-Za-z0-9._~+/=%-]+',
);

/// Matrix 4S のリカバリーキー（空白あり・空白なしの両方）。
final RegExp matrixRecoveryKeyPattern = RegExp(
  r'\bEs[1-9A-HJ-NP-Za-km-z]{2}(?:\s+[1-9A-HJ-NP-Za-km-z]{4}){11}\b'
  r'|\bEs[1-9A-HJ-NP-Za-km-z]{46}\b',
);

/// クラッシュログへ追加で適用する Matrix 固有のマスクパターン。
final List<RegExp> matrixCrashLogPatterns = List.unmodifiable([
  matrixTokenPattern,
  matrixRecoveryKeyPattern,
]);

/// Matrix 固有のマスクパターンをサニタイザーへ登録する。
///
/// `CrashLogger.initialize` より前に呼ぶことで、ネイティブ層へ同期される
/// `extraPatterns` にも含まれる。
void registerMatrixCrashLogPatterns() {
  CrashLogSanitizer.instance.addPatterns(matrixCrashLogPatterns);
}

/// クラッシュレポートに載せるアプリのビルド情報を整形する。
String formatCrashLogAppInfo(BuildInfo info) {
  final version = info.versionName ?? 'dev';
  final build = info.buildNumber == null ? '-' : '${info.buildNumber}';
  final sha = info.shortSha ?? '-';
  final repo = info.repository ?? '-';
  return '${AppConfig.appName} $version (channel=${info.channel.name}, '
      'build=$build, sha=$sha, repo=$repo)';
}

/// このアプリ向けのクラッシュロガー設定。
CrashLoggerConfig crashLoggerConfigFor(BuildInfo info) => CrashLoggerConfig(
  appName: AppConfig.appName,
  appInfo: formatCrashLogAppInfo(info),
  maxFiles: 20,
);
