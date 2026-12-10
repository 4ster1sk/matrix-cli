// ログイン直後に表示する暗号化の初期設定。
//
// - 新規アカウント: リカバリーキーを生成して表示する
// - 既存アカウントの新しいデバイス: リカバリーキーの入力 or 他デバイスでの検証
// - どちらも「あとで」でスキップできる（設定画面から再開できる）

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/client_manager.dart';
import '../../core/logging.dart';
import 'key_backup.dart';
import 'verification_dialog.dart';

/// 「あとで」を押したかどうか（起動中だけ保持）。
final e2eeSetupSkippedProvider =
    NotifierProvider<_SkipNotifier, bool>(_SkipNotifier.new);

class _SkipNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void skip() => state = true;
}

class BootstrapWizard extends ConsumerStatefulWidget {
  const BootstrapWizard({super.key, required this.info, this.asPage = true});

  final CryptoSetupInfo info;

  /// true: 全画面（ログイン直後）、false: ダイアログ内（設定から開いた場合）
  final bool asPage;

  @override
  ConsumerState<BootstrapWizard> createState() => _BootstrapWizardState();
}

class _BootstrapWizardState extends ConsumerState<BootstrapWizard> {
  final _keyInput = TextEditingController();
  String? _recoveryKey;
  String? _error;
  bool _busy = false;
  bool _savedConfirmed = false;

  @override
  void dispose() {
    _keyInput.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
    } catch (e, s) {
      log('e2ee').warning('暗号化の設定に失敗しました', e, s);
      _error = e.toString();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _finish() {
    ref.invalidate(cryptoSetupInfoProvider);
    if (!widget.asPage && mounted) Navigator.of(context).maybePop();
  }

  Future<void> _verifyWithOtherDevice() => _run(() async {
        final client = ref.read(clientProvider);
        final ok = await startSelfVerification(context, client);
        if (!ok) return;
        final userId = client.userID;
        if (userId != null) {
          try {
            await client.updateUserDeviceKeys(additionalUsers: {userId});
          } catch (_) {}
        }
        try {
          await client.encryption?.keyManager.loadAllKeys();
        } catch (_) {}
        _finish();
      });

  @override
  Widget build(BuildContext context) {
    final content = MvCard(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(children: [
            Icon(Icons.lock_outline, color: MvColors.accentBright),
            SizedBox(width: 10),
            Text('エンドツーエンド暗号化',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: MvColors.textStrong)),
          ]),
          const SizedBox(height: 16),
          ..._body(),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: MvColors.danger, fontSize: 12)),
          ],
        ],
      ),
    );
    if (!widget.asPage) return content;
    return Scaffold(
      backgroundColor: MvColors.background,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480), child: content),
        ),
      ),
    );
  }

  List<Widget> _body() {
    final client = ref.read(clientProvider);

    if (_recoveryKey != null) {
      return [
        const Text('リカバリーキーを保存してください', style: MvText.section),
        const SizedBox(height: 8),
        const Text(
            '新しいデバイスで過去の暗号化メッセージを読むときに必要です。パスワードマネージャーなど安全な場所に保存してください。',
            style: MvText.dim),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
              color: MvColors.input, borderRadius: MvRadius.brLg),
          child: SelectableText(_recoveryKey!,
              style: MvText.code.copyWith(fontSize: 14, height: 1.6)),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _recoveryKey!));
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('コピーしました')));
              }
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('コピー'),
          ),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _savedConfirmed,
          onChanged: (v) => setState(() => _savedConfirmed = v ?? false),
          title: const Text('安全な場所に保存しました', style: TextStyle(fontSize: 13)),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        FilledButton(
            onPressed: _savedConfirmed ? _finish : null,
            child: const Text('完了')),
      ];
    }

    switch (widget.info.status) {
      case CryptoSetupStatus.unavailable:
        return [
          const Text('暗号化ライブラリを読み込めなかったため、暗号化ルームは利用できません。'),
          const SizedBox(height: 16),
          FilledButton(onPressed: _skip, child: const Text('続ける')),
        ];
      case CryptoSetupStatus.ready:
        return [
          const Text('このデバイスは設定済みです。'),
          const SizedBox(height: 16),
          FilledButton(onPressed: _finish, child: const Text('閉じる')),
        ];
      case CryptoSetupStatus.notInitialized:
        return [
          Text(
            widget.info.hasOtherDevices
                ? 'このアカウントにはまだ暗号化バックアップが見つかりませんでした。他のデバイスを使用中の場合は検証するか、新しく暗号化を設定してください。'
                : 'このアカウントにはまだ暗号化の鍵がありません。鍵を作成し、バックアップ用のリカバリーキーを発行します。',
            style: const TextStyle(height: 1.5),
          ),
          const SizedBox(height: 20),
          if (widget.info.hasOtherDevices) ...[
            FilledButton.icon(
              onPressed: _busy ? null : _verifyWithOtherDevice,
              icon: const Icon(Icons.devices, size: 18),
              label: const Text('他のデバイスで検証'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        final key = await createCryptoIdentity(client);
                        setState(() => _recoveryKey = key);
                      }),
              child: Text(_busy ? '作成しています…' : '新しく暗号化を設定する'),
            ),
          ] else
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        final key = await createCryptoIdentity(client);
                        setState(() => _recoveryKey = key);
                      }),
              child: Text(_busy ? '作成しています…' : '暗号化を設定する'),
            ),
          const SizedBox(height: 8),
          TextButton(onPressed: _busy ? null : _skip, child: const Text('あとで')),
        ];
      case CryptoSetupStatus.needsRestore:
        return [
          Text(
            widget.info.hasSsss
                ? 'このデバイスで暗号化メッセージを読むには、他のデバイスで検証するか、リカバリーキーを入力してください。'
                : 'このデバイスで暗号化メッセージを読むには、ログイン済みの他のデバイスで検証してください。',
            style: const TextStyle(height: 1.5),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _verifyWithOtherDevice,
            icon: const Icon(Icons.devices, size: 18),
            label: const Text('他のデバイスで検証'),
          ),
          if (widget.info.hasSsss) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _keyInput,
              enabled: !_busy,
              decoration: const InputDecoration(
                hintText: 'リカバリーキー（EsT… の 48 文字）またはパスフレーズ',
                prefixIcon: Icon(Icons.key, size: 18),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await restoreWithRecoveryKey(client, _keyInput.text);
                        _finish();
                      }),
              child: Text(_busy ? '復元しています…' : 'リカバリーキーで復元'),
            ),
          ] else ...[
            const SizedBox(height: 12),
            const Text(
              'このアカウントにはリカバリーキーが設定されていません。',
              style: MvText.dim,
            ),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _busy ? null : _confirmReset,
                style: TextButton.styleFrom(foregroundColor: MvColors.danger),
                child: const Text('キーを失くした（リセット）'),
              ),
              TextButton(onPressed: _busy ? null : _skip, child: const Text('あとで')),
            ],
          ),
        ];
    }
  }

  void _skip() {
    ref.read(e2eeSetupSkippedProvider.notifier).skip();
    if (!widget.asPage) Navigator.of(context).maybePop();
  }

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('暗号化をリセットしますか？'),
        content: const Text(
            '新しい鍵を作り直します。過去の暗号化メッセージは読めなくなり、他のユーザーには再検証が必要になります。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('キャンセル')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: MvColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('リセット'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final client = ref.read(clientProvider);
    await _run(() async {
      final key = await createCryptoIdentity(client);
      setState(() => _recoveryKey = key);
    });
  }
}
