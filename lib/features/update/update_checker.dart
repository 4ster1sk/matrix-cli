// Releases の `nightly` に、いま動いているものより新しいビルドがあるかを確かめる。
//
// main に push されるたびに CI（.github/workflows/build.yaml の publish-nightly）が
// プレリリース `nightly` を差し替え、成果物と一緒に nightly.json を置く。
//
//   {"build": 1234, "commit": "<sha>", "title": "<コミットの 1 行目>", "created_at": "..."}
//
// nightly.json はリリースの添付ファイルとして取るので、GitHub API の利用制限は受けない。

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';

import 'build_info.dart';

/// Nightly のリリースのタグ。
const kNightlyTag = 'nightly';

/// Nightly の情報を書いた添付ファイル。
const kNightlyManifest = 'nightly.json';

/// Nightly のリリースのページ（ダウンロード先）。
Uri nightlyReleasePage(String repository) =>
    Uri.https('github.com', '/$repository/releases/tag/$kNightlyTag');

/// nightly.json の URL。
Uri nightlyManifestUrl(String repository) => Uri.https(
  'github.com',
  '/$repository/releases/download/$kNightlyTag/$kNightlyManifest',
);

/// Nightly のビルド 1 件。
@immutable
class RemoteBuild {
  const RemoteBuild({
    required this.buildNumber,
    required this.commitSha,
    required this.pageUrl,
    this.title,
    this.createdAt,
  });

  /// ビルド番号（main のコミット数）。
  final int buildNumber;
  final String commitSha;

  /// リリースのページ（成果物のダウンロード先）。
  final Uri pageUrl;

  /// コミットメッセージの 1 行目。
  final String? title;
  final DateTime? createdAt;

  String get shortSha =>
      commitSha.length < 7 ? commitSha : commitSha.substring(0, 7);

  /// nightly.json から作る。必要な値が欠けていれば null。
  static RemoteBuild? fromManifest(
    Map<String, Object?> json, {
    required String repository,
  }) {
    final number = json['build'];
    final sha = json['commit'];
    if (number is! int || sha is! String || sha.isEmpty) return null;
    final title = json['title'];
    final created = json['created_at'];
    return RemoteBuild(
      buildNumber: number,
      commitSha: sha,
      pageUrl: nightlyReleasePage(repository),
      title: title is String && title.isNotEmpty ? title.split('\n').first : null,
      createdAt: created is String ? DateTime.tryParse(created) : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RemoteBuild &&
      other.buildNumber == buildNumber &&
      other.commitSha == commitSha &&
      other.pageUrl == pageUrl;

  @override
  int get hashCode => Object.hash(buildNumber, commitSha, pageUrl);
}

/// [latest] が [current] より新しいビルドか。
///
/// ビルド番号は main のコミット数なので増えていく。同じコミットなら新しくない。
bool isNewerBuild(BuildInfo current, RemoteBuild latest) {
  final number = current.buildNumber;
  if (number == null) return false;
  if (latest.buildNumber <= number) return false;
  return latest.commitSha != current.commitSha;
}

/// 確かめられなかったとき。
class UpdateCheckException implements Exception {
  const UpdateCheckException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Nightly の最新のビルドを取る。まだ Nightly が無ければ null。
Future<RemoteBuild?> fetchLatestNightly(
  http.Client client,
  String repository, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final res = await client
      .get(
        nightlyManifestUrl(repository),
        headers: const {
          'Accept': 'application/json, application/octet-stream',
          'User-Agent': 'MatrixVoice-UpdateCheck',
        },
      )
      .timeout(timeout);
  // Nightly をまだ出していない（差し替えの途中も一瞬無くなる）。
  if (res.statusCode == 404) return null;
  if (res.statusCode == 403 || res.statusCode == 429) {
    throw const UpdateCheckException('GitHub の利用制限に達しました。しばらくしてから確かめてください');
  }
  if (res.statusCode != 200) {
    throw UpdateCheckException('GitHub から応答がありません（HTTP ${res.statusCode}）');
  }
  final Object? body;
  try {
    body = jsonDecode(utf8.decode(res.bodyBytes));
  } on FormatException {
    throw const UpdateCheckException('Nightly の情報を読めません');
  }
  if (body is! Map) throw const UpdateCheckException('Nightly の情報を読めません');
  final build = RemoteBuild.fromManifest(
    body.cast<String, Object?>(),
    repository: repository,
  );
  if (build == null) throw const UpdateCheckException('Nightly の情報を読めません');
  return build;
}
