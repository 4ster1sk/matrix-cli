// クラッシュログに含まれる機密情報をマスクする。
//
// Layer 1: 実行中のトークンなど、動的に登録されたシークレットの完全一致置換。
// Layer 2: 認証ヘッダ・JWT・URL の資格情報・クエリパラメータ・JSON / Map の
//          機密キー・リカバリーキー・PEM 秘密鍵のパターンマッチ置換。

import 'package:meta/meta.dart';

const _redacted = '[REDACTED]';
const _redactedPattern = r'\[REDACTED\]';

/// Layer 2 の機密キー。大文字小文字を無視し、snake_case / camelCase の両方を
/// 同じパターンで扱う。`token_type` や `expires_in` を誤爆しないよう、
/// キー名の前後は [A-Za-z0-9_-] 以外の境界に限定する。
const _secretKeyPattern =
    r'access_?token|refresh_?token|id_?token|login_?token|auth_?token|'
    r'session_?token|client_?secret|api_?token|api_?key|secret_?key|'
    r'access_?key|signing_?key|recovery_?key|private_?key|code_?verifier|'
    r'session_?key|key_?material|passphrase|passcode|passwd|password|'
    r'authorization|set-cookie|cookie|secret|jwt|token|'
    r'x[-_](?:api[-_]?key|api[-_]?token|auth[-_]?token|access[-_]?token|'
    r'session[-_]?token|matrix[-_]?access[-_]?token|csrf[-_]?token|'
    r'refresh[-_]?token|id[-_]?token|secret[-_]?key|signing[-_]?key)';

final _pemPrivateKey = RegExp(
  r'-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----',
  caseSensitive: false,
);

final _pemPrivateKeyTruncated = RegExp(
  r'-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*$',
  caseSensitive: false,
);

final _urlCredentials = RegExp(
  r'\b([A-Za-z][A-Za-z0-9+.-]*://)([^/\s:@]+):([^/\s@]+)@',
);

final _urlTokenUserInfo = RegExp(r'\b([A-Za-z][A-Za-z0-9+.-]*://)([^/\s@:]+)@');

final _authHeader = RegExp(
  r'''\b(Proxy-Authorization|Authorization)[ \t]*:[ \t]*(?:'''
  r'''(?!(?:"|'))(?:(Bearer|Basic)[ \t]+(?:\[REDACTED\]|[^\r\n,;"'}\]]+))'''
  r'''|'''
  r'''(?!(?:"|'))(?!(?:Bearer|Basic)\b)'''
  r'''(?:[A-Za-z][A-Za-z0-9_-]*[ \t]+)?(\[REDACTED\]|[^\r\n}\]]+)'''
  r''')''',
  caseSensitive: false,
);

final _cookieHeader = RegExp(
  r'\b(Set-Cookie|Cookie)[ \t]*:[ \t]*[^\r\n]+',
  caseSensitive: false,
);

final _secretHeader = RegExp(
  r'''\b(X-(?:[A-Za-z0-9]+-)*(?:Token|Key|Secret))[ \t]*:[ \t]*'''
  r'''(\[REDACTED\]|[^\r\n}\]]+)''',
  caseSensitive: false,
);

final _queryParam = RegExp(
  r'([?&#](?:access_?token|refresh_?token|id_?token|login_?token|'
  r'loginToken|auth_?token|session_?token|client_?secret|recovery_?key|'
  r'private_?key|code_?verifier|session_?key|key_?material|passphrase|'
  r'passcode|passwd|password|secret_?key|api_?key|api_?token|access_?key|'
  r'signing_?key|secret|jwt|token|code)=)([^&\s#]+)',
  caseSensitive: false,
);

final _jwtPattern = RegExp(
  r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}',
);

final _matrixToken = RegExp(
  r'\b(?:syt|syr|syg|mat|mar|mda|mct)_[A-Za-z0-9._~+/=%-]+',
);

final _bearerStandalone = RegExp(
  r'''Bearer[ \t]+(?:\[REDACTED\]|[^\s,;"'}\]]+)''',
  caseSensitive: false,
);

final _matrixRecoveryKey = RegExp(
  r'\bEs[1-9A-HJ-NP-Za-km-z]{2}(?:\s+[1-9A-HJ-NP-Za-km-z]{4}){11}\b'
  r'|\bEs[1-9A-HJ-NP-Za-km-z]{46}\b',
);

final _jsonDoubleQuoted = RegExp(
  '"($_secretKeyPattern)"(\\s*[:=]\\s*)"(?:\\\\.|[^"\\\\])*"',
  caseSensitive: false,
);

final _jsonSingleQuoted = RegExp(
  "'($_secretKeyPattern)'(\\s*[:=]\\s*)'(?:\\\\.|[^'\\\\])*'",
  caseSensitive: false,
);

final _quotedKeyUnquotedValue = RegExp(
  '(["\'])($_secretKeyPattern)\\1(\\s*[:=]\\s*)'
  '(?!(?:["\']))($_redactedPattern|\\[[^\\[\\]]*\\]|\\{[^{}]*\\}|[^,\\s}\\]]+)',
  caseSensitive: false,
);

final _unquotedSecretPair = RegExp(
  '(?<![A-Za-z0-9_-])($_secretKeyPattern)(?![A-Za-z0-9_-])'
  '(\\s*[:=]\\s*)'
  '(?!(?:Bearer|Basic)\\s+\\[REDACTED\\])'
  '($_redactedPattern'
  '|"(?:\\\\.|[^"\\\\])*"'
  "|'(?:\\\\.|[^'\\\\])*'"
  '|\\[[^\\[\\]]*\\]'
  '|\\{[^{}]*\\}'
  '|[^\\s,;}\\]]+)',
  caseSensitive: false,
);

final _percentEscape = RegExp(r'%[0-9A-Fa-f]{2}');

String _lowercasePercentEscapes(String value) =>
    value.replaceAllMapped(_percentEscape, (m) => m[0]!.toLowerCase());

/// パターンベース（Layer 2）のサニタイズ。純粋関数。
///
/// ホームサーバーのホスト名・Matrix ユーザー ID（`@user:example.com`）・
/// ルーム ID はマスクせず残す。
String sanitizeCrashLogText(String text) {
  if (text.isEmpty) return text;
  var out = text;

  out = out.replaceAll(_pemPrivateKey, _redacted);
  out = out.replaceAll(_pemPrivateKeyTruncated, _redacted);
  out = out.replaceAllMapped(_urlCredentials, (m) => '${m[1]}$_redacted@');
  out = out.replaceAllMapped(_urlTokenUserInfo, (m) => '${m[1]}$_redacted@');
  out = out.replaceAllMapped(_authHeader, (m) {
    final name = m[1]!;
    final bearerOrBasic = m[2];
    if (bearerOrBasic != null) {
      return '$name: $bearerOrBasic $_redacted';
    }
    return '$name: $_redacted';
  });
  out = out.replaceAllMapped(_cookieHeader, (m) => '${m[1]}: $_redacted');
  out = out.replaceAllMapped(_secretHeader, (m) => '${m[1]}: $_redacted');
  out = out.replaceAllMapped(_queryParam, (m) => '${m[1]}$_redacted');
  out = out.replaceAll(_jwtPattern, _redacted);
  out = out.replaceAll(_matrixToken, _redacted);
  out = out.replaceAllMapped(_bearerStandalone, (_) => 'Bearer $_redacted');
  out = out.replaceAll(_matrixRecoveryKey, _redacted);

  out = out.replaceAllMapped(
    _jsonDoubleQuoted,
    (m) => '"${m[1]}"${m[2]}"$_redacted"',
  );
  out = out.replaceAllMapped(
    _jsonSingleQuoted,
    (m) => "'${m[1]}'${m[2]}'$_redacted'",
  );
  out = out.replaceAllMapped(_quotedKeyUnquotedValue, (m) {
    final value = m[4]!;
    if (value == _redacted) return m[0]!;
    return '${m[1]}${m[2]}${m[1]}${m[3]}$_redacted';
  });
  out = out.replaceAllMapped(_unquotedSecretPair, (m) {
    final value = m[3]!;
    if (value == _redacted) return m[0]!;
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      final quote = value[0];
      return '${m[1]}${m[2]}$quote$_redacted$quote';
    }
    return '${m[1]}${m[2]}$_redacted';
  });

  return out;
}

/// クラッシュログのサニタイザー。
///
/// 動的に登録されたシークレットプロバイダーから実行中のトークンを取得し、
/// 直近に見かけた非空トークン（最大 8 件）とあわせて Layer 1 の完全一致置換を
/// 行ったあと、[sanitizeCrashLogText] で Layer 2 のパターン置換を行う。
class CrashLogSanitizer {
  CrashLogSanitizer._();

  static final CrashLogSanitizer instance = CrashLogSanitizer._();

  static const _maxRecentSecrets = 8;
  static const _minSecretLength = 8;

  final List<Iterable<String?> Function()> _providers = [];
  final List<String> _recentSecrets = [];

  /// シークレットプロバイダーを登録する。同じ関数オブジェクトの重複登録は無視する。
  void registerSecretProvider(Iterable<String?> Function() provider) {
    if (_providers.contains(provider)) return;
    _providers.add(provider);
  }

  /// 登録済みプロバイダーと保持中のシークレットをすべて消去する。
  void clearSecretProviders() {
    _providers.clear();
    _recentSecrets.clear();
  }

  /// シークレットを収集する。プロバイダーの例外は握りつぶす。
  void _collectSecrets(Set<String> out) {
    void consider(String? value) {
      if (value == null || value.length < _minSecretLength) return;
      out.add(value);
      _recentSecrets.remove(value);
      _recentSecrets.add(value);
      while (_recentSecrets.length > _maxRecentSecrets) {
        _recentSecrets.removeAt(0);
      }
    }

    for (final provider in List.of(_providers)) {
      try {
        for (final value in provider()) {
          consider(value);
        }
      } catch (_) {
        // プロバイダーが壊れていてもサニタイズは続行する。
      }
    }
    for (final value in List.of(_recentSecrets)) {
      out.add(value);
    }
  }

  /// テキスト全体をサニタイズする。
  String sanitize(String text) {
    if (text.isEmpty) return text;
    final secrets = <String>{};
    _collectSecrets(secrets);

    var out = text;
    if (secrets.isNotEmpty) {
      final ordered = secrets.toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      for (final secret in ordered) {
        final variants = <String>{
          secret,
          Uri.encodeQueryComponent(secret),
          Uri.encodeComponent(secret),
        };
        for (final variant in variants) {
          if (variant.isEmpty) continue;
          out = out.replaceAll(variant, _redacted);
          final lower = _lowercasePercentEscapes(variant);
          if (lower != variant) {
            out = out.replaceAll(lower, _redacted);
          }
        }
      }
    }
    return sanitizeCrashLogText(out);
  }

  @visibleForTesting
  void resetForTest() {
    clearSecretProviders();
  }
}
