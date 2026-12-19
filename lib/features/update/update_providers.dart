// 新しいビルドの確認（設定・定期確認・通知を出すか）。

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging.dart';
import '../../l10n/generated/app_localizations.dart';
import 'build_info.dart';
import 'update_checker.dart';

/// [UpdateCheckFailure] をユーザー向けの文言へ変換する。
String formatUpdateError(UpdateCheckFailure error, AppLocalizations l10n) =>
    switch (error.code) {
      UpdateCheckErrorCode.rateLimited => l10n.updateErrorRateLimited,
      UpdateCheckErrorCode.httpError => l10n.updateErrorHttp(
        error.statusCode ?? 0,
      ),
      UpdateCheckErrorCode.invalidManifest => l10n.updateErrorInvalidManifest,
      UpdateCheckErrorCode.connectionFailed => l10n.updateErrorConnectionFailed,
    };

/// 起動してから最初に確かめるまでの時間（起動直後の通信と重ならないように少し待つ）。
const kUpdateCheckInitialDelay = Duration(seconds: 20);

/// 定期的に確かめる間隔。
const kUpdateCheckInterval = Duration(hours: 6);

@immutable
class UpdateSettings {
  const UpdateSettings({this.enabled = true, this.dismissedBuild});

  factory UpdateSettings.fromJson(Map<String, Object?> j) => UpdateSettings(
    enabled: j['enabled'] is bool ? j['enabled']! as bool : true,
    dismissedBuild: j['dismissedBuild'] is int
        ? j['dismissedBuild'] as int
        : null,
  );

  /// 新しいビルドを確かめるか。
  final bool enabled;

  /// 通知を閉じたビルドの番号。これ以下のビルドでは通知しない。
  final int? dismissedBuild;

  UpdateSettings copyWith({bool? enabled, int? dismissedBuild}) =>
      UpdateSettings(
        enabled: enabled ?? this.enabled,
        dismissedBuild: dismissedBuild ?? this.dismissedBuild,
      );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'dismissedBuild': ?dismissedBuild,
  };
}

const _prefsKey = 'update_settings.v1';

class UpdateSettingsNotifier extends AsyncNotifier<UpdateSettings> {
  @override
  Future<UpdateSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return const UpdateSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const UpdateSettings();
      return UpdateSettings.fromJson(decoded.cast<String, Object?>());
    } on FormatException {
      return const UpdateSettings();
    }
  }

  Future<void> change(UpdateSettings Function(UpdateSettings) f) async {
    final current = state.hasValue
        ? state.requireValue
        : await future.catchError((Object _) => const UpdateSettings());
    if (!ref.mounted) return;
    final next = f(current);
    state = AsyncData(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
    } catch (e, s) {
      log('update').warning('アップデート確認の設定を保存できませんでした', e, s);
    }
  }

  /// このビルドの通知を閉じる（もっと新しいビルドが出たらまた通知する）。
  Future<void> dismiss(int buildNumber) => change(
    (s) => s.copyWith(
      dismissedBuild:
          s.dismissedBuild == null || s.dismissedBuild! < buildNumber
          ? buildNumber
          : s.dismissedBuild,
    ),
  );
}

final updateSettingsProvider =
    AsyncNotifierProvider<UpdateSettingsNotifier, UpdateSettings>(
      UpdateSettingsNotifier.new,
    );

/// 実行中のアプリのビルド（テストで差し替える）。
final buildInfoProvider = Provider<BuildInfo>((ref) => currentBuild);

/// GitHub API に使う HTTP クライアント（テストで差し替える）。
final updateHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// 確認の結果。
@immutable
class UpdateStatus {
  const UpdateStatus({
    this.latest,
    this.checkedAt,
    this.error,
    this.checking = false,
  });

  /// 最後に確かめたときの Nightly の最新ビルド。
  final RemoteBuild? latest;
  final DateTime? checkedAt;

  /// 最後の確認が失敗したときの理由。
  final UpdateCheckFailure? error;
  final bool checking;

  UpdateStatus copyWith({
    RemoteBuild? latest,
    DateTime? checkedAt,
    UpdateCheckFailure? error,
    bool clearError = false,
    bool? checking,
  }) => UpdateStatus(
    latest: latest ?? this.latest,
    checkedAt: checkedAt ?? this.checkedAt,
    error: clearError ? null : (error ?? this.error),
    checking: checking ?? this.checking,
  );
}

/// 起動後と一定間隔で Releases の Nightly を見に行く。
///
/// CI のビルドでないとき（手元のビルド）と、設定で切っているときは何もしない。
class UpdateCheckNotifier extends Notifier<UpdateStatus> {
  Timer? _timer;

  @override
  UpdateStatus build() {
    final enabled = ref.watch(
      updateSettingsProvider.select((s) => s.value?.enabled),
    );
    final info = ref.watch(buildInfoProvider);
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    if (enabled == true && info.isCiBuild) {
      _schedule(kUpdateCheckInitialDelay);
    }
    return const UpdateStatus();
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(
        check().whenComplete(() {
          if (ref.mounted) _schedule(kUpdateCheckInterval);
        }),
      );
    });
  }

  /// いま確かめる（設定画面の「今すぐ確認」からも呼ぶ）。
  Future<void> check() async {
    final info = ref.read(buildInfoProvider);
    final repo = info.repository;
    if (!info.isCiBuild || repo == null || state.checking) return;
    final client = ref.read(updateHttpClientProvider);
    state = state.copyWith(checking: true);
    try {
      final latest = await fetchLatestNightly(client, repo);
      if (!ref.mounted) return;
      state = UpdateStatus(
        latest: latest ?? state.latest,
        checkedAt: DateTime.now(),
      );
      if (latest != null && isNewerBuild(info, latest)) {
        log('update').info(
          '新しい Nightly ビルドがあります: ${latest.buildNumber}（${latest.shortSha}）',
        );
      }
    } catch (e) {
      log('update').fine('新しいビルドを確かめられませんでした: $e');
      if (!ref.mounted) return;
      state = state.copyWith(
        checking: false,
        checkedAt: DateTime.now(),
        error: e is UpdateCheckException
            ? e.toFailure()
            : const UpdateCheckFailure(UpdateCheckErrorCode.connectionFailed),
      );
    }
  }
}

final updateCheckProvider = NotifierProvider<UpdateCheckNotifier, UpdateStatus>(
  UpdateCheckNotifier.new,
);

/// 通知するビルド（無ければ null）。
///
/// 自分より新しく、まだ閉じていないものだけ。設定で切っていれば出さない。
final availableUpdateProvider = Provider<RemoteBuild?>((ref) {
  final settings = ref.watch(updateSettingsProvider).value;
  if (settings == null || !settings.enabled) return null;
  final latest = ref.watch(updateCheckProvider.select((s) => s.latest));
  if (latest == null) return null;
  if (!isNewerBuild(ref.watch(buildInfoProvider), latest)) return null;
  final dismissed = settings.dismissedBuild;
  if (dismissed != null && latest.buildNumber <= dismissed) return null;
  return latest;
});
