// 暗号化アイデンティティ（クロス署名 + 鍵バックアップ + SSSS）の状態と操作。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import '../../core/client_manager.dart';
import '../../l10n/generated/app_localizations.dart';

enum CryptoSetupStatus {
  /// E2EE が使えない（vodozemac の読み込みに失敗した等）。
  unavailable,

  /// アカウントにクロス署名・鍵バックアップがない（新規アカウントなど）。
  notInitialized,

  /// アカウントには既存の暗号化アイデンティティがあるが、このデバイスはまだ未検証・未復元。
  needsRestore,

  /// このデバイスは検証済みで利用可能。
  ready,
}

/// 状態判定に必要な暗号化アイデンティティのスナップショット。
class CryptoIdentitySnapshot {
  const CryptoIdentitySnapshot({
    required this.encryptionEnabled,
    required this.initialized,
    required this.connected,
    required this.crossSigningEnabled,
    required this.keyBackupEnabled,
    required this.hasServerCrossSigning,
    required this.hasSsss,
    required this.hasOtherDevices,
    required this.isSelfSigned,
    required this.crossSigningCached,
    required this.keyBackupCached,
  });

  final bool encryptionEnabled;
  final bool initialized;
  final bool connected;
  final bool crossSigningEnabled;
  final bool keyBackupEnabled;
  final bool hasServerCrossSigning;
  final bool hasSsss;
  final bool hasOtherDevices;
  final bool isSelfSigned;
  final bool crossSigningCached;
  final bool keyBackupCached;
}

/// UI 表示に必要な暗号化セットアップ情報。
class CryptoSetupInfo {
  const CryptoSetupInfo({
    required this.status,
    required this.hasSsss,
    required this.hasKeyBackup,
    required this.hasOtherDevices,
  });

  final CryptoSetupStatus status;
  final bool hasSsss;
  final bool hasKeyBackup;
  final bool hasOtherDevices;
}

/// スナップショットからセットアップ状態を分類する純粋関数。
///
/// SDK の `getCryptoIdentityState().initialized` は「クロス署名と鍵バックアップの両方が
/// SSSS にあること」を要求するため、クロス署名のみ有効（鍵バックアップ未設定や SSSS 未設定）
/// の既存アカウントでも `false` になる。そのまま新規扱いすると既存鍵の上書きリセットを
/// 引き起こすため、サーバー上のクロス署名公開鍵や部分的な SSSS も考慮して判定する。
CryptoSetupStatus classifyCryptoSetupStatus(CryptoIdentitySnapshot s) {
  if (!s.encryptionEnabled) return CryptoSetupStatus.unavailable;

  final hasExistingIdentity =
      s.initialized ||
      s.crossSigningEnabled ||
      s.keyBackupEnabled ||
      s.hasServerCrossSigning;

  if (!hasExistingIdentity) return CryptoSetupStatus.notInitialized;

  if (s.initialized && s.connected) return CryptoSetupStatus.ready;

  final needsCrossSigning = s.crossSigningEnabled || s.hasServerCrossSigning;
  final crossSigningReady =
      !needsCrossSigning || s.isSelfSigned || s.crossSigningCached;
  final keyBackupReady = !s.keyBackupEnabled || s.keyBackupCached;

  if (crossSigningReady && keyBackupReady) {
    return CryptoSetupStatus.ready;
  }
  return CryptoSetupStatus.needsRestore;
}

Future<CryptoSetupInfo> loadCryptoSetupInfo(Client client) async {
  if (!client.encryptionEnabled) {
    return const CryptoSetupInfo(
      status: CryptoSetupStatus.unavailable,
      hasSsss: false,
      hasKeyBackup: false,
      hasOtherDevices: false,
    );
  }

  final s = await client.getCryptoIdentityState();
  final userId = client.userID;
  if (userId != null &&
      (client.userDeviceKeys[userId] == null ||
          client.userDeviceKeys[userId]?.masterKey == null)) {
    try {
      await client.updateUserDeviceKeys(additionalUsers: {userId});
    } catch (_) {}
  }

  final userKeys = userId != null ? client.userDeviceKeys[userId] : null;
  final hasServerCrossSigning = userKeys?.masterKey != null;
  final hasOtherDevices =
      userKeys?.deviceKeys.keys.any((id) => id != client.deviceID) ?? false;
  final encryption = client.encryption;
  final hasSsss =
      s.crossSigningEnabled ||
      s.keyBackupEnabled ||
      (encryption?.ssss.defaultKeyId != null);
  final crossSigningCached = await encryption?.crossSigning.isCached() ?? false;
  final keyBackupCached = await encryption?.keyManager.isCached() ?? false;
  final isSelfSigned = encryption?.crossSigning.isSelfSigned ?? false;

  final snapshot = CryptoIdentitySnapshot(
    encryptionEnabled: client.encryptionEnabled,
    initialized: s.initialized,
    connected: s.connected,
    crossSigningEnabled: s.crossSigningEnabled,
    keyBackupEnabled: s.keyBackupEnabled,
    hasServerCrossSigning: hasServerCrossSigning,
    hasSsss: hasSsss,
    hasOtherDevices: hasOtherDevices,
    isSelfSigned: isSelfSigned,
    crossSigningCached: crossSigningCached,
    keyBackupCached: keyBackupCached,
  );

  return CryptoSetupInfo(
    status: classifyCryptoSetupStatus(snapshot),
    hasSsss: hasSsss,
    hasKeyBackup: s.keyBackupEnabled,
    hasOtherDevices: hasOtherDevices,
  );
}

Future<CryptoSetupStatus> loadCryptoSetupStatus(Client client) async =>
    (await loadCryptoSetupInfo(client)).status;

/// 現在の暗号化セットアップ情報。操作のあとは ref.invalidate(cryptoSetupInfoProvider) する。
final cryptoSetupInfoProvider = FutureProvider<CryptoSetupInfo>((ref) {
  final client = ref.watch(clientProvider);
  return loadCryptoSetupInfo(client);
});

/// 現在の状態のみが必要な箇所向けのプロバイダ。
final cryptoSetupStatusProvider = FutureProvider<CryptoSetupStatus>((
  ref,
) async {
  final info = await ref.watch(cryptoSetupInfoProvider.future);
  return info.status;
});

/// 新規に暗号化アイデンティティを作り、リカバリーキーを返す。
/// 既存の設定がある場合は消して作り直す（リカバリーキーを失くした場合のリセット）。
Future<String> createCryptoIdentity(Client client, {String? passphrase}) =>
    client.initCryptoIdentity(passphrase: passphrase);

/// リカバリーキー（またはパスフレーズ）で鍵を復元し、このデバイスを自己署名する。
/// クロス署名のみ・バックアップ未設定など部分構成の SSSS にも対応する。
Future<void> restoreWithRecoveryKey(
  Client client,
  String keyOrPassphrase,
  AppLocalizations l10n,
) async {
  final trimmed = keyOrPassphrase.trim();
  if (trimmed.isEmpty) {
    throw Exception(l10n.e2eeRecoveryKeyRequired);
  }
  final s = await client.getCryptoIdentityState();
  if (s.initialized) {
    await client.restoreCryptoIdentity(trimmed);
  } else {
    final encryption = client.encryption;
    if (encryption == null) {
      throw Exception(l10n.e2eeEncryptionUnavailable);
    }
    final handle = encryption.ssss.open();
    await handle.unlock(keyOrPassphrase: trimmed, postUnlock: true);
    await handle.maybeCacheAll();
    if (encryption.crossSigning.enabled &&
        !encryption.crossSigning.isSelfSigned) {
      await encryption.crossSigning.selfSign(
        keyOrPassphrase: trimmed,
        openSsss: handle,
      );
    }
  }
  // バックアップ済みのルーム鍵をまとめて取得しておく（失敗しても個別に再要求される）。
  try {
    await client.encryption?.keyManager.loadAllKeys();
  } catch (_) {}
}

/// 暗号化状態に関係しそうな同期の中身。
class CryptoStateChange {
  const CryptoStateChange({
    this.accountData = false,
    this.toDevice = false,
    this.ownDeviceList = false,
  });

  /// クロス署名・SSSS・鍵バックアップのアカウントデータが変わった。
  final bool accountData;

  /// シークレット共有（m.secret.send）か、暗号化された to-device が届いた。
  /// シークレットは暗号化されて届くため、m.room.encrypted も含める。
  final bool toDevice;

  /// 自分のデバイス一覧（署名を含む）が変わった。
  final bool ownDeviceList;
}

/// 状態を読み直すべきか。
///
/// 暗号化された to-device はルーム鍵の共有や通話の鍵（io.element.call.encryption_keys）でも
/// 頻繁に届く。読み直すたびに getCryptoIdentityState がアカウントデータを GET するので、
/// 検証済み（ready）になったあとは to-device だけをきっかけに読み直さない。
bool shouldRefreshCryptoState(
  CryptoStateChange change,
  CryptoSetupStatus? current,
) {
  if (change.accountData || change.ownDeviceList) return true;
  return change.toDevice && current != CryptoSetupStatus.ready;
}

/// 他デバイスからの検証・シークレット共有・アカウントデータ更新などで
/// 暗号化状態が変わったことを検知するためのストリーム。
Stream<CryptoStateChange> cryptoStateChanges(Client client) => client
    .onSync
    .stream
    .map(
      (s) => CryptoStateChange(
        accountData:
            s.accountData?.any(
              (e) =>
                  e.type.startsWith('m.cross_signing') ||
                  e.type.startsWith('m.secret_storage') ||
                  e.type == EventTypes.MegolmBackup,
            ) ??
            false,
        toDevice:
            s.toDevice?.any(
              (e) =>
                  e.type == EventTypes.SecretSend ||
                  e.type == EventTypes.Encrypted,
            ) ??
            false,
        ownDeviceList:
            client.userID != null &&
            (s.deviceLists?.changed?.contains(client.userID) ?? false),
      ),
    )
    .where((c) => c.accountData || c.toDevice || c.ownDeviceList);
