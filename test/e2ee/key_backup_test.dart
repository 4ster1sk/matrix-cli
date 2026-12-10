import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/features/e2ee/key_backup.dart';

void main() {
  CryptoIdentitySnapshot snap({
    bool encryptionEnabled = true,
    bool initialized = false,
    bool connected = false,
    bool crossSigningEnabled = false,
    bool keyBackupEnabled = false,
    bool hasServerCrossSigning = false,
    bool hasSsss = false,
    bool hasOtherDevices = false,
    bool isSelfSigned = false,
    bool crossSigningCached = false,
    bool keyBackupCached = false,
  }) =>
      CryptoIdentitySnapshot(
        encryptionEnabled: encryptionEnabled,
        initialized: initialized,
        connected: connected,
        crossSigningEnabled: crossSigningEnabled,
        keyBackupEnabled: keyBackupEnabled,
        hasServerCrossSigning: hasServerCrossSigning,
        hasSsss: hasSsss,
        hasOtherDevices: hasOtherDevices,
        isSelfSigned: isSelfSigned,
        crossSigningCached: crossSigningCached,
        keyBackupCached: keyBackupCached,
      );

  test('暗号化が無効なら unavailable', () {
    expect(
      classifyCryptoSetupStatus(snap(encryptionEnabled: false)),
      CryptoSetupStatus.unavailable,
    );
  });

  test('クロス署名もバックアップもない新規アカウントは notInitialized', () {
    expect(
      classifyCryptoSetupStatus(snap()),
      CryptoSetupStatus.notInitialized,
    );
  });

  test('フル構成で未接続なら needsRestore、接続済みなら ready', () {
    expect(
      classifyCryptoSetupStatus(
        snap(
          initialized: true,
          crossSigningEnabled: true,
          keyBackupEnabled: true,
          hasServerCrossSigning: true,
          hasSsss: true,
        ),
      ),
      CryptoSetupStatus.needsRestore,
    );
    expect(
      classifyCryptoSetupStatus(
        snap(
          initialized: true,
          connected: true,
          crossSigningEnabled: true,
          keyBackupEnabled: true,
          hasServerCrossSigning: true,
          hasSsss: true,
          isSelfSigned: true,
          crossSigningCached: true,
          keyBackupCached: true,
        ),
      ),
      CryptoSetupStatus.ready,
    );
  });

  test('クロス署名のみ有効（鍵バックアップ未設定）の既存アカウントは needsRestore になり検証後は ready', () {
    // 従来は initialized == false のため notInitialized と誤判定されていた。
    expect(
      classifyCryptoSetupStatus(
        snap(
          crossSigningEnabled: true,
          hasServerCrossSigning: true,
          hasSsss: true,
          hasOtherDevices: true,
        ),
      ),
      CryptoSetupStatus.needsRestore,
    );
    expect(
      classifyCryptoSetupStatus(
        snap(
          crossSigningEnabled: true,
          hasServerCrossSigning: true,
          hasSsss: true,
          hasOtherDevices: true,
          isSelfSigned: true,
        ),
      ),
      CryptoSetupStatus.ready,
    );
  });

  test('SSSS なし・サーバー上にクロス署名公開鍵のみある場合も needsRestore になり自己署名後は ready', () {
    expect(
      classifyCryptoSetupStatus(
        snap(
          hasServerCrossSigning: true,
          hasOtherDevices: true,
        ),
      ),
      CryptoSetupStatus.needsRestore,
    );
    expect(
      classifyCryptoSetupStatus(
        snap(
          hasServerCrossSigning: true,
          hasOtherDevices: true,
          isSelfSigned: true,
        ),
      ),
      CryptoSetupStatus.ready,
    );
  });

  test('フル構成で自己署名済みでも鍵バックアップが未キャッシュなら needsRestore', () {
    expect(
      classifyCryptoSetupStatus(
        snap(
          initialized: true,
          crossSigningEnabled: true,
          keyBackupEnabled: true,
          hasServerCrossSigning: true,
          hasSsss: true,
          isSelfSigned: true,
          crossSigningCached: true,
          keyBackupCached: false,
        ),
      ),
      CryptoSetupStatus.needsRestore,
    );
  });

  test('鍵バックアップのみ有効なアカウントは未キャッシュなら needsRestore、キャッシュ済みなら ready', () {
    expect(
      classifyCryptoSetupStatus(
        snap(
          keyBackupEnabled: true,
          hasSsss: true,
        ),
      ),
      CryptoSetupStatus.needsRestore,
    );
    expect(
      classifyCryptoSetupStatus(
        snap(
          keyBackupEnabled: true,
          hasSsss: true,
          keyBackupCached: true,
        ),
      ),
      CryptoSetupStatus.ready,
    );
  });

  group('shouldRefreshCryptoState', () {
    const toDevice = CryptoStateChange(toDevice: true);
    test('検証済みになったあとは to-device だけでは読み直さない', () {
      expect(shouldRefreshCryptoState(toDevice, CryptoSetupStatus.ready), isFalse);
    });
    test('未検証・未取得のあいだは to-device（シークレット共有）で読み直す', () {
      expect(shouldRefreshCryptoState(toDevice, CryptoSetupStatus.needsRestore), isTrue);
      expect(shouldRefreshCryptoState(toDevice, null), isTrue);
    });
    test('アカウントデータや自分のデバイス一覧の変化は常に読み直す', () {
      const accountData = CryptoStateChange(accountData: true);
      const deviceList = CryptoStateChange(ownDeviceList: true);
      expect(shouldRefreshCryptoState(accountData, CryptoSetupStatus.ready), isTrue);
      expect(shouldRefreshCryptoState(deviceList, CryptoSetupStatus.ready), isTrue);
    });
  });
}
