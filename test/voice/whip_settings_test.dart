// WHIP 設定（ポートとベアラートークン）の永続化のテスト。

import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sardry/core/secure_store.dart';
import 'package:sardry/features/voice/whip/whip_models.dart';
import 'package:sardry/features/voice/whip/whip_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// キーストアが使えない環境を模した SecureStore。
class _UnavailableSecureStore extends SecureStore {
  _UnavailableSecureStore() : super(const FlutterSecureStorage());

  @override
  bool get isAvailable => false;

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<bool> writeChecked(String key, String value) async => false;
}

/// 書き込みを遅らせて競合を再現する SecureStore。
class _DelayedSecureStore extends SecureStore {
  _DelayedSecureStore() : super(const FlutterSecureStorage());

  final Map<String, String> values = {};
  Completer<void>? gate;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<({bool ok, String? value})> readChecked(String key) async =>
      (ok: true, value: values[key]);

  @override
  Future<void> write(String key, String value) async {
    await writeChecked(key, value);
  }

  @override
  Future<bool> writeChecked(String key, String value) async {
    final wait = gate;
    if (wait != null) await wait.future;
    values[key] = value;
    return true;
  }
}

/// probe は成功しているが書き込みだけ失敗する SecureStore。
class _WriteFailSecureStore extends SecureStore {
  _WriteFailSecureStore() : super(const FlutterSecureStorage());

  final Map<String, String> values = {};
  int writeCalls = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<({bool ok, String? value})> readChecked(String key) async =>
      (ok: true, value: values[key]);

  @override
  Future<void> write(String key, String value) async {
    await writeChecked(key, value);
  }

  @override
  Future<bool> writeChecked(String key, String value) async {
    writeCalls++;
    return false;
  }
}

/// probe は成功しているが読み込みだけ失敗する SecureStore。
class _ReadFailSecureStore extends SecureStore {
  _ReadFailSecureStore() : super(const FlutterSecureStorage());

  String? stored = 'stored-token-value';
  int readCalls = 0;
  int writeCalls = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<({bool ok, String? value})> readChecked(String key) async {
    readCalls++;
    return (ok: false, value: null);
  }

  @override
  Future<void> write(String key, String value) async {
    await writeChecked(key, value);
  }

  @override
  Future<bool> writeChecked(String key, String value) async {
    writeCalls++;
    stored = value;
    return true;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('WhipSettingsStore', () {
    test('最初の読み込みでトークンを作り保存する', () async {
      final config = await WhipSettingsStore().load();
      expect(config.port, kDefaultWhipPort);
      expect(config.token, isNotEmpty);
      // 32 バイトを base64url (パディングなし) にした長さ。
      expect(config.token.length, 43);
      expect(config.token, isNot(contains('=')));

      final again = await WhipSettingsStore().load();
      expect(again.token, config.token);
      expect(again, config);

      // トークンはキーストアにだけ保存され、shared_preferences には出ない。
      final secure = await const FlutterSecureStorage().read(
        key: 'sardry.voice_whip.token.v1',
      );
      expect(secure, config.token);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isNot(contains('voice_whip.v1')));
      for (final key in prefs.getKeys()) {
        expect(prefs.get(key).toString(), isNot(contains(config.token)));
      }
      expect(whipCrashLogSecrets(), contains(config.token));
    });

    test('作り直すと別のトークンになり、保存される', () async {
      final store = WhipSettingsStore();
      final first = await store.load();
      final next = await store.regenerateToken();
      expect(next.token, isNot(first.token));
      expect(next.port, first.port);

      final loaded = await WhipSettingsStore().load();
      expect(loaded.token, next.token);
    });

    test('ポートを保存し、範囲外は丸める', () async {
      final store = WhipSettingsStore();
      final saved = await store.savePort(16000);
      expect(saved.port, 16000);
      expect((await store.load()).port, 16000);

      expect((await store.savePort(1)).port, kMinWhipPort);
      expect((await store.load()).port, kMinWhipPort);
      expect((await store.savePort(99999)).port, kMaxWhipPort);
      expect((await store.load()).port, kMaxWhipPort);
    });

    test('プレビュー設定は既定 ON で、保存すると再現する', () async {
      final store = WhipSettingsStore();
      expect(await store.loadPreviewEnabled(), kDefaultWhipPreviewEnabled);

      expect(await store.savePreviewEnabled(false), isFalse);
      expect(await store.loadPreviewEnabled(), isFalse);

      expect(await store.savePreviewEnabled(true), isTrue);
      expect(await store.loadPreviewEnabled(), isTrue);
    });

    test('旧形式の平文トークンは移行せず、使わない', () async {
      SharedPreferences.setMockInitialValues({
        'voice_whip.v1': '{"port":3456,"token":"legacy-plaintext-token"}',
      });
      final config = await WhipSettingsStore().load();
      expect(config.port, kDefaultWhipPort);
      expect(config.token, isNot('legacy-plaintext-token'));
      expect(config.token.length, 43);
    });

    test('型が合わないポートは既定値を使う', () async {
      SharedPreferences.setMockInitialValues({'voice_whip.port.v1': '15944'});
      final config = await WhipSettingsStore().load();
      expect(config.port, kDefaultWhipPort);
    });

    test('キーストアが使えないときはメモリに保持し、セッション中は同じトークン', () async {
      final store = WhipSettingsStore(secureStore: _UnavailableSecureStore());
      final first = await store.load();
      final again = await store.load();
      expect(again.token, first.token);

      final regenerated = await store.regenerateToken();
      expect(regenerated.token, isNot(first.token));
      expect((await store.load()).token, regenerated.token);

      final otherStore = WhipSettingsStore(
        secureStore: _UnavailableSecureStore(),
      );
      final other = await otherStore.load();
      expect(other.token, isNotEmpty);
    });

    test('probe が成功していても書き込み失敗時はメモリのトークンを使う', () async {
      final secure = _WriteFailSecureStore();
      final store = WhipSettingsStore(secureStore: secure);
      final first = await store.load();
      expect(first.token, isNotEmpty);
      expect(secure.writeCalls, 1);
      expect(secure.values, isEmpty);

      // メモリのトークンを使い、再生成しない。
      final again = await store.load();
      expect(again.token, first.token);
      expect(secure.writeCalls, 1);

      final regenerated = await store.regenerateToken();
      expect(regenerated.token, isNot(first.token));
      expect(secure.writeCalls, 2);
      expect((await store.load()).token, regenerated.token);
      expect(secure.writeCalls, 2);

      final savedPort = await store.savePort(16000);
      expect(savedPort.token, regenerated.token);
      expect(secure.writeCalls, 2);
    });

    test('probe が成功していても読み込み失敗時は保存済みトークンを上書きしない', () async {
      final secure = _ReadFailSecureStore();
      final store = WhipSettingsStore(secureStore: secure);
      final first = await store.load();
      expect(first.token, isNotEmpty);
      expect(first.token, isNot(secure.stored));
      expect(secure.readCalls, 1);
      expect(secure.writeCalls, 0);
      expect(secure.stored, 'stored-token-value');

      // セッション中はメモリのトークンを使い続ける。
      final again = await store.load();
      expect(again.token, first.token);
      expect(secure.readCalls, 1);
      expect(secure.writeCalls, 0);

      final savedPort = await store.savePort(16000);
      expect(savedPort.token, first.token);
      expect(secure.writeCalls, 0);
      expect(secure.stored, 'stored-token-value');
    });

    test('ポートとトークンの read-modify-write が競合しない', () async {
      final secure = _DelayedSecureStore();
      final store = WhipSettingsStore(secureStore: secure);
      final initial = await store.load();
      final gate = Completer<void>();
      secure.gate = gate;
      final savePort = store.savePort(16000);
      final regenerate = store.regenerateToken();
      gate.complete();
      secure.gate = null;
      final results = await Future.wait([savePort, regenerate]);
      expect(results[0].port, 16000);
      expect(results[1].port, 16000);
      expect(results[1].token, isNot(initial.token));

      final loaded = await store.load();
      expect(loaded.port, 16000);
      expect(loaded.token, results[1].token);
    });
  });

  group('トークン生成', () {
    test('生成したトークンは重複しない', () {
      final tokens = {for (var i = 0; i < 32; i++) newWhipToken()};
      expect(tokens.length, 32);
    });
  });

  group('モデル', () {
    test('ポートの範囲丸め', () {
      expect(clampWhipPort(80), kMinWhipPort);
      expect(clampWhipPort(15944), 15944);
      expect(clampWhipPort(70000), kMaxWhipPort);
    });

    test('リレーのコーデック名から変換する (H.264 のみ対応)', () {
      expect(WhipVideoCodec.fromName('h264'), WhipVideoCodec.h264);
      expect(WhipVideoCodec.fromName('AV1'), isNull);
      expect(WhipVideoCodec.fromName('vp8'), isNull);
      expect(WhipVideoCodec.fromName(''), isNull);
    });

    test('toString はトークンを伏せる', () {
      final config = const WhipConfig(port: 15944, token: 'secret-token');
      expect(config.toString(), contains('15944'));
      expect(config.toString(), isNot(contains('secret-token')));
    });
  });
}
