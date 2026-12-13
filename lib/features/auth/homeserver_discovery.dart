// ホームサーバーの探索と、使えるログイン方式の判定。

import 'package:matrix/matrix.dart';

enum LoginMethod {
  /// OAuth 2.0（MSC3861 / MAS）。matrix.org はこれが推奨。
  oauth,

  /// 従来の SSO（m.login.sso）。
  sso,

  /// ユーザー名とパスワード（m.login.password）。
  password,
}

class HomeserverInfo {
  const HomeserverInfo({
    required this.baseUrl,
    required this.methods,
    this.authMetadata,
    this.ssoProviders = const [],
  });

  final Uri baseUrl;

  /// 優先順（oauth → sso → password）に並べた、使えるログイン方式。
  final List<LoginMethod> methods;
  final GetAuthMetadataResponse? authMetadata;

  /// m.login.sso の identity_providers（あれば）。
  final List<({String id, String name})> ssoProviders;

  LoginMethod? get preferred => methods.isEmpty ? null : methods.first;
}

/// ホームサーバー入力の書式エラー。
enum HomeserverFormatError { empty, invalidUrl }

/// [normalizeHomeserverInput] の書式エラー。UI は [reason] から文言を選ぶ。
class HomeserverFormatException extends FormatException {
  const HomeserverFormatException(super.message, this.reason, {this.input});

  final HomeserverFormatError reason;

  /// ユーザーが入力した文字列（エラー表示に含める）。
  final String? input;
}

/// 入力（`matrix.org`、`https://matrix.example.com` など）を URL にする。
Uri normalizeHomeserverInput(String input) {
  var s = input.trim();
  if (s.isEmpty) {
    throw const HomeserverFormatException(
      'Homeserver is required',
      HomeserverFormatError.empty,
    );
  }
  // @user:server 形式で入力された場合はサーバー部分を使う。
  if (s.startsWith('@') && s.contains(':')) s = s.substring(s.indexOf(':') + 1);
  if (!s.contains('://')) s = 'https://$s';
  final Uri uri;
  try {
    uri = Uri.parse(s);
  } on FormatException {
    throw HomeserverFormatException(
      'Invalid homeserver URL: $input',
      HomeserverFormatError.invalidUrl,
      input: input,
    );
  }
  if (uri.host.isEmpty) {
    throw HomeserverFormatException(
      'Invalid homeserver URL: $input',
      HomeserverFormatError.invalidUrl,
      input: input,
    );
  }
  return uri.replace(path: uri.path.replaceAll(RegExp(r'/+$'), ''));
}

/// SDK の checkHomeserver を呼び、ログイン方式を決める。
/// 成功すると client.homeserver が設定される。
Future<HomeserverInfo> discoverHomeserver(Client client, String input) async {
  final (_, _, flows, authMetadata) = await client.checkHomeserver(
    normalizeHomeserverInput(input),
    fetchAuthMetadata: true,
  );

  final methods = <LoginMethod>[];
  if (authMetadata != null) methods.add(LoginMethod.oauth);

  final ssoProviders = <({String id, String name})>[];
  for (final flow in flows) {
    if (flow.type == AuthenticationTypes.sso) {
      if (!methods.contains(LoginMethod.sso)) methods.add(LoginMethod.sso);
      final idps = flow.additionalProperties['identity_providers'];
      if (idps is List) {
        for (final idp in idps.whereType<Map<String, Object?>>()) {
          final id = idp['id'];
          final name = idp['name'];
          if (id is String) {
            ssoProviders.add((id: id, name: name is String ? name : id));
          }
        }
      }
    }
  }
  if (flows.any((f) => f.type == AuthenticationTypes.password)) {
    methods.add(LoginMethod.password);
  }

  return HomeserverInfo(
    baseUrl: client.homeserver!,
    methods: methods,
    authMetadata: authMetadata,
    ssoProviders: ssoProviders,
  );
}
