// User-Interactive Authentication（クロス署名鍵のアップロードなどで要求される再認証）。
//
// - m.login.password: パスワードを入力してもらう
// - m.oauth / org.matrix.cross_signing_reset（OAuth 2.0 のサーバー）:
//   ブラウザで承認ページを開き、承認後に続行する
// - その他: フォールバックのウェブページを開く

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';

Future<void> handleUiaRequest(
    BuildContext context, Client client, UiaRequest<dynamic> uia) async {
  if (uia.state != UiaRequestState.waitForUser || uia.nextStages.isEmpty) {
    return;
  }
  final stage = uia.nextStages.first;
  final session = uia.session;

  if (stage == AuthenticationTypes.password) {
    final password = await _askPassword(context);
    if (password == null) {
      uia.cancel(Exception('キャンセルしました'));
      return;
    }
    await uia.completeStage(AuthenticationPassword(
      session: session,
      password: password,
      identifier: AuthenticationUserIdentifier(user: client.userID!),
    ));
    return;
  }

  // ブラウザで承認するステージ。
  final params = uia.params[stage];
  Uri? url;
  if (params is Map && params['url'] is String) {
    url = Uri.tryParse(params['url'] as String);
  }
  url ??= client.homeserver?.resolve(
    '_matrix/client/v3/auth/${Uri.encodeComponent(stage)}/fallback/web?session=${Uri.encodeQueryComponent(session ?? '')}',
  );
  if (url == null || !context.mounted) {
    uia.cancel(Exception('この認証方式には対応していません: $stage'));
    return;
  }
  await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('ブラウザで承認してください'),
      content: const Text(
          'この操作にはアカウントの確認が必要です。ブラウザで開いたページで承認してから「続行」を押してください。'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('続行')),
      ],
    ),
  );
  if (ok != true) {
    uia.cancel(Exception('キャンセルしました'));
    return;
  }
  await uia.completeStage(AuthenticationData(session: session));
}

Future<String?> _askPassword(BuildContext context) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('パスワードの確認'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('続けるにはアカウントのパスワードを入力してください。', style: MvText.dim),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'パスワード'),
            onSubmitted: (v) => Navigator.pop(context, v),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('キャンセル')),
        FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('OK')),
      ],
    ),
  ).whenComplete(controller.dispose);
}
