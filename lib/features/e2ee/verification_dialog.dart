// デバイス検証（絵文字 SAS）のダイアログ。
//
// 自分から始める場合: startSelfVerification()
// 他デバイスから要求された場合: client.onKeyVerificationRequest を受けて showVerificationDialog()

import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';

import '../../app/theme.dart';

/// 自分の他のデバイスに検証を要求する。
Future<bool> startSelfVerification(BuildContext context, Client client) async {
  final userId = client.userID;
  if (userId == null) {
    throw Exception('ログイン情報が取得できません');
  }
  var keys = client.userDeviceKeys[userId];
  if (keys == null || keys.deviceKeys.length <= 1) {
    await client.updateUserDeviceKeys(additionalUsers: {userId});
    keys = client.userDeviceKeys[userId];
  }
  if (keys == null) {
    throw Exception('デバイス鍵の取得に失敗しました。少し待ってからもう一度お試しください');
  }
  final hasOther = keys.deviceKeys.keys.any((id) => id != client.deviceID);
  if (!hasOther) {
    throw Exception('検証できる他のデバイスが見つかりません');
  }
  final verification = await keys.startVerification();
  if (!context.mounted) return false;
  return showVerificationDialog(context, verification);
}

Future<bool> showVerificationDialog(
    BuildContext context, KeyVerification verification) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => VerificationDialog(verification: verification),
  );
  return result ?? false;
}

class VerificationDialog extends StatefulWidget {
  const VerificationDialog({super.key, required this.verification});
  final KeyVerification verification;

  @override
  State<VerificationDialog> createState() => _VerificationDialogState();
}

class _VerificationDialogState extends State<VerificationDialog> {
  final _ssssInput = TextEditingController();
  KeyVerification get v => widget.verification;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    v.onUpdate = () {
      if (mounted) setState(() {});
    };
  }

  @override
  void dispose() {
    v.onUpdate = null;
    _ssssInput.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (title, body, actions) = _content(context);
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            body,
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: const TextStyle(color: MvColors.danger, fontSize: 12)),
            ],
          ],
        ),
      ),
      actions: actions,
    );
  }

  (String, Widget, List<Widget>) _content(BuildContext context) {
    Widget cancel([String label = 'キャンセル']) => TextButton(
          onPressed: _busy
              ? null
              : () async {
                  await v.cancel('m.user');
                  if (context.mounted) Navigator.pop(context, false);
                },
          child: Text(label),
        );

    if (v.canceled) {
      return (
        '検証を中止しました',
        Text('理由: ${v.canceledReason ?? v.canceledCode ?? '不明'}', style: MvText.dim),
        [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('閉じる'))],
      );
    }

    switch (v.state) {
      case KeyVerificationState.askAccept:
        return (
          '検証のリクエスト',
          Text('${v.userId}（${v.deviceId ?? '新しいデバイス'}）から検証を求められています。'),
          [
            TextButton(
                onPressed: _busy
                    ? null
                    : () async {
                        await v.rejectVerification();
                        if (context.mounted) Navigator.pop(context, false);
                      },
                child: const Text('拒否')),
            FilledButton(
                onPressed: _busy ? null : () => _act(v.acceptVerification),
                child: const Text('受け入れる')),
          ],
        );
      case KeyVerificationState.askChoice:
        return (
          '検証方法の選択',
          const Text('絵文字を比べて検証します。'),
          [
            cancel(),
            FilledButton(
                onPressed: _busy
                    ? null
                    : () => _act(() => v.continueVerification(EventTypes.Sas)),
                child: const Text('絵文字で検証')),
          ],
        );
      case KeyVerificationState.askSSSS:
        return (
          'リカバリーキーの確認',
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'クロス署名鍵をロック解除するにはリカバリーキーまたはパスフレーズを入力してください。入力せずにスキップして続行することもできます。',
                style: MvText.dim,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ssssInput,
                enabled: !_busy,
                decoration: const InputDecoration(
                  hintText: 'リカバリーキーまたはパスフレーズ',
                  prefixIcon: Icon(Icons.key, size: 18),
                ),
              ),
            ],
          ),
          [
            cancel(),
            TextButton(
              onPressed: _busy ? null : () => _act(() => v.openSSSS(skip: true)),
              child: const Text('スキップ'),
            ),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _act(() => v.openSSSS(
                        keyOrPassphrase: _ssssInput.text.trim(),
                      )),
              child: const Text('ロック解除'),
            ),
          ],
        );
      case KeyVerificationState.askSas:
        final emojis = v.sasTypes.contains('emoji') ? v.sasEmojis : const <KeyVerificationEmoji>[];
        return (
          '絵文字を比べてください',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('相手の画面に同じ絵文字が同じ順番で表示されているか確認してください。',
                  style: MvText.dim),
              const SizedBox(height: 16),
              if (emojis.isNotEmpty)
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final e in emojis)
                      SizedBox(
                        width: 72,
                        child: Column(children: [
                          Text(e.emoji, style: const TextStyle(fontSize: 34)),
                          const SizedBox(height: 4),
                          Text(e.name, style: MvText.dim, textAlign: TextAlign.center),
                        ]),
                      ),
                  ],
                )
              else
                Text(v.sasNumbers.join('  '),
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            ],
          ),
          [
            TextButton(
                onPressed: _busy ? null : () => _act(v.rejectSas),
                child: const Text('一致しない')),
            FilledButton(
                onPressed: _busy ? null : () => _act(v.acceptSas),
                child: const Text('一致する')),
          ],
        );
      case KeyVerificationState.done:
        return (
          '検証しました',
          const Row(children: [
            Icon(Icons.verified_user, color: MvColors.accentBright),
            SizedBox(width: 10),
            Expanded(child: Text('このデバイスは信頼済みになりました。')),
          ]),
          [FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('完了'))],
        );
      case KeyVerificationState.error:
        return (
          '検証に失敗しました',
          const Text('もう一度やり直してください。'),
          [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('閉じる'))],
        );
      case KeyVerificationState.waitingAccept:
      case KeyVerificationState.waitingSas:
      case KeyVerificationState.showQRSuccess:
      case KeyVerificationState.confirmQRScan:
        return (
          '相手の操作を待っています',
          const Row(children: [
            SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 12),
            Expanded(child: Text('もう一方のデバイスで検証を受け入れてください。')),
          ]),
          [cancel()],
        );
    }
  }
}
