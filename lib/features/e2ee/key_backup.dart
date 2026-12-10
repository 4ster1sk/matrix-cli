// 暗号化アイデンティティ（クロス署名 + 鍵バックアップ + SSSS）の状態と操作。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import '../../core/client_manager.dart';

enum CryptoSetupStatus {
  /// E2EE が使えない（vodozemac の読み込みに失敗した等）。
  unavailable,

  /// アカウントにクロス署名・鍵バックアップがない（新規アカウントなど）。
  notInitialized,

  /// アカウントには設定済みだが、このデバイスはまだ鍵を持っていない。
  needsRestore,

  /// このデバイスは鍵を持っていて、検証済み。
  ready,
}

Future<CryptoSetupStatus> loadCryptoSetupStatus(Client client) async {
  if (!client.encryptionEnabled) return CryptoSetupStatus.unavailable;
  final s = await client.getCryptoIdentityState();
  if (!s.initialized) return CryptoSetupStatus.notInitialized;
  if (!s.connected) return CryptoSetupStatus.needsRestore;
  return CryptoSetupStatus.ready;
}

/// 現在の状態。操作のあとは ref.invalidate(cryptoSetupStatusProvider) する。
final cryptoSetupStatusProvider = FutureProvider<CryptoSetupStatus>((ref) {
  final client = ref.watch(clientProvider);
  return loadCryptoSetupStatus(client);
});

/// 新規に暗号化アイデンティティを作り、リカバリーキーを返す。
/// 既存の設定がある場合は消して作り直す（リカバリーキーを失くした場合のリセット）。
Future<String> createCryptoIdentity(Client client, {String? passphrase}) =>
    client.initCryptoIdentity(passphrase: passphrase);

/// リカバリーキー（またはパスフレーズ）で鍵を復元し、このデバイスを自己署名する。
/// 鍵バックアップの鍵も SSSS から取り出されるので、過去のメッセージも復号できる。
Future<void> restoreWithRecoveryKey(Client client, String keyOrPassphrase) async {
  await client.restoreCryptoIdentity(keyOrPassphrase.trim());
  // バックアップ済みのルーム鍵をまとめて取得しておく（失敗しても個別に再要求される）。
  try {
    await client.encryption?.keyManager.loadAllKeys();
  } catch (_) {}
}

/// 他デバイスからの検証などで状態が変わったことを検知するためのストリーム。
Stream<void> cryptoStateChanges(Client client) => client.onSync.stream
    .where((s) =>
        s.accountData?.any((e) =>
            e.type.startsWith('m.cross_signing') ||
            e.type.startsWith('m.secret_storage') ||
            e.type == EventTypes.MegolmBackup) ??
        false)
    .map((_) {});
