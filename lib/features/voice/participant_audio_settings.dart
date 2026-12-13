// 参加者（ユーザー単位）のリモート音声ノイズ除去オーバーライド設定の永続化。

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging.dart';

/// ユーザー単位のノイズ除去オーバーライド（`userId -> bool`）を shared_preferences に保存する。
///
/// マップに存在しないユーザーには [AudioSettings.defaultRemoteNoiseSuppression] が使われる。
/// 読み書きに失敗しても例外は投げない（通話や UI を止めないためログだけ残す）。
class ParticipantNoiseSuppressionStore {
  const ParticipantNoiseSuppressionStore();

  static const _key = 'voice_participant_ns.v1';

  Future<Map<String, bool>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        log('voice').warning('保存されたユーザー別ノイズ除去設定が JSON オブジェクトではないため無視します');
        return const {};
      }
      final users = decoded['users'];
      if (users is! Map) {
        log('voice').warning('保存されたユーザー別ノイズ除去設定に users が無いため無視します');
        return const {};
      }
      final out = <String, bool>{};
      for (final entry in users.entries) {
        final userId = entry.key;
        final enabled = entry.value;
        if (userId is! String || userId.isEmpty || enabled is! bool) {
          log('voice').fine('ユーザー別ノイズ除去設定のエントリが不正なため無視します: $userId');
          continue;
        }
        out[userId] = enabled;
      }
      return out;
    } on Object catch (e) {
      log('voice').warning('保存されたユーザー別ノイズ除去設定の読み込みに失敗しました', e);
      return const {};
    }
  }

  Future<void> save(Map<String, bool> overrides) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final users = <String, bool>{};
      for (final entry in overrides.entries) {
        if (entry.key.isEmpty) continue;
        users[entry.key] = entry.value;
      }
      await prefs.setString(_key, jsonEncode({'users': users}));
    } on Object catch (e) {
      log('voice').warning('ユーザー別ノイズ除去設定の保存に失敗しました', e);
    }
  }
}
