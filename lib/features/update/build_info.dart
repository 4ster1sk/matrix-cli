// このアプリがどのビルドか（CI が --dart-define で埋め込む）。
//
// GitHub Actions のビルドでは .github/workflows/build.yaml が次を渡す。
// - MV_BUILD_NUMBER: ビルド番号（main のコミット数。Nightly と同じ数え方）
// - MV_BUILD_SHA: ビルドしたコミット（github.sha）
// - MV_BUILD_REPO: リポジトリ（github.repository。フォークは自分のリポジトリを見る）
//
// 手元の `flutter build` / `flutter run` では何も渡らないので、開発ビルドとして扱う。

import 'package:meta/meta.dart';

import '../../l10n/generated/app_localizations.dart';

@immutable
class BuildInfo {
  const BuildInfo({this.buildNumber, this.commitSha, this.repository});

  /// --dart-define で埋め込まれた値。
  factory BuildInfo.fromEnvironment() {
    const number = String.fromEnvironment('MV_BUILD_NUMBER');
    const sha = String.fromEnvironment('MV_BUILD_SHA');
    const repo = String.fromEnvironment('MV_BUILD_REPO');
    return BuildInfo(
      buildNumber: int.tryParse(number),
      commitSha: sha.isEmpty ? null : sha,
      repository: _validRepo(repo),
    );
  }

  /// ビルド番号（main のコミット数）。開発ビルドは null。
  final int? buildNumber;
  final String? commitSha;

  /// `owner/name`。
  final String? repository;

  /// CI でビルドされ、新しいビルドを確かめられるか。
  bool get isCiBuild => buildNumber != null && repository != null;

  String? get shortSha => commitSha == null || commitSha!.length < 7
      ? commitSha
      : commitSha!.substring(0, 7);

  /// 「ビルド 123（abc1234）」「開発ビルド」。
  String label(AppLocalizations l10n) {
    final number = buildNumber;
    if (number == null) return l10n.updateBuildDev;
    final sha = shortSha;
    return sha == null
        ? l10n.updateBuildNumber(number)
        : l10n.updateBuildNumberWithSha(number, sha);
  }

  static final _repoPattern = RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');

  static String? _validRepo(String s) => _repoPattern.hasMatch(s) ? s : null;
}

/// 実行中のアプリのビルド情報。
final currentBuild = BuildInfo.fromEnvironment();
