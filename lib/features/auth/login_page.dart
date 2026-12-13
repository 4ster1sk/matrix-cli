// ログイン画面。
//
// 1. ホームサーバーを入力 → 2. 使える方式を表示（OAuth 2.0 → SSO → パスワード）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/theme.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/app_config.dart';
import '../../core/client_manager.dart';
import '../../core/logging.dart';
import 'homeserver_discovery.dart';
import 'oidc_login.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _homeserver = TextEditingController(text: AppConfig.defaultHomeserver);
  final _user = TextEditingController();
  final _password = TextEditingController();

  HomeserverInfo? _info;
  bool _busy = false;
  String? _busyLabel;
  String? _error;
  bool _showPassword = false;

  @override
  void dispose() {
    _homeserver.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Client get _client => ref.read(clientProvider);

  Future<void> _run(String label, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _busyLabel = label;
      _error = null;
    });
    try {
      await action();
    } on LoginCancelled catch (e) {
      _error = e.message;
    } on MatrixException catch (e) {
      _error = _describeMatrixError(e);
    } catch (e, s) {
      log('auth').warning('ログインに失敗しました', e, s);
      _error = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  String _describeMatrixError(MatrixException e) => switch (e.error) {
        MatrixError.M_FORBIDDEN => 'ユーザー名またはパスワードが違います',
        MatrixError.M_USER_DEACTIVATED => 'このアカウントは無効化されています',
        MatrixError.M_LIMIT_EXCEEDED => '試行回数が多すぎます。しばらく待ってからやり直してください',
        _ => e.errorMessage,
      };

  Future<void> _discover() => _run('サーバーを確認しています…', () async {
        final info = await discoverHomeserver(_client, _homeserver.text);
        if (info.methods.isEmpty) {
          throw const LoginCancelled('このサーバーで使えるログイン方式がありません');
        }
        setState(() {
          _info = info;
          _showPassword = info.preferred == LoginMethod.password;
        });
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MvColors.background,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.9, -0.9),
            radius: 1.4,
            colors: [Color(0x2286B300), Color(0x0838BDF8), Color(0x00111215)],
            stops: [0, 0.45, 1],
          ),
        ),
        // グラデーションは画面全体に敷き、操作要素だけをセーフエリア内に置く。
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: MvCard(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _Logo(),
                      const SizedBox(height: 24),
                      if (_info == null) ..._buildServerStep() else ..._buildMethodStep(_info!),
                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        _ErrorBox(message: _error!),
                      ],
                      if (_busy) ...[
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(strokeWidth: 2)),
                            const SizedBox(width: 10),
                            Text(_busyLabel ?? '', style: MvText.dim),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildServerStep() => [
        const Text('ホームサーバー', style: MvText.section),
        const SizedBox(height: 8),
        TextField(
          key: const Key('login.homeserver'),
          controller: _homeserver,
          enabled: !_busy,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'matrix.org',
            prefixIcon: Icon(Icons.dns_outlined, size: 18),
          ),
          onSubmitted: (_) => _discover(),
        ),
        const SizedBox(height: 6),
        const Text('matrix.org などの公開サーバー、または自分のサーバーのアドレス',
            style: MvText.dim),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('login.continue'),
          onPressed: _busy ? null : _discover,
          child: const Text('続ける'),
        ),
      ];

  List<Widget> _buildMethodStep(HomeserverInfo info) {
    final client = _client;
    return [
      Row(
        children: [
          const Icon(Icons.dns_outlined, size: 16, color: MvColors.accentBright),
          const SizedBox(width: 8),
          Expanded(
            child: Text(info.baseUrl.host,
                style: MvText.code.copyWith(fontSize: 12.5)),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                      _info = null;
                      _error = null;
                    }),
            child: const Text('変更'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (info.methods.contains(LoginMethod.oauth)) ...[
        FilledButton.icon(
          key: const Key('login.oauth'),
          onPressed: _busy
              ? null
              : () => _run('ブラウザでログインを完了してください…',
                  () => loginWithOAuth(client)),
          icon: const Icon(Icons.open_in_browser, size: 18),
          label: const Text('ブラウザでログイン'),
        ),
        const SizedBox(height: 6),
        const Text('OAuth 2.0。パスワードはこのアプリに渡りません（推奨）',
            style: MvText.dim, textAlign: TextAlign.center),
        const SizedBox(height: 12),
      ],
      if (!info.methods.contains(LoginMethod.oauth) &&
          info.methods.contains(LoginMethod.sso)) ...[
        if (info.ssoProviders.isEmpty)
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _run('ブラウザでログインを完了してください…',
                    () => loginWithSso(client)),
            icon: const Icon(Icons.open_in_browser, size: 18),
            label: const Text('SSO でログイン'),
          )
        else
          for (final idp in info.ssoProviders)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run('ブラウザでログインを完了してください…',
                        () => loginWithSso(client, identityProviderId: idp.id)),
                child: Text('${idp.name} でログイン'),
              ),
            ),
        const SizedBox(height: 12),
      ],
      if (info.methods.contains(LoginMethod.password)) ...[
        if (!_showPassword)
          TextButton(
            onPressed: () => setState(() => _showPassword = true),
            child: const Text('パスワードでログイン'),
          )
        else ..._buildPasswordForm(client),
      ],
    ];
  }

  List<Widget> _buildPasswordForm(Client client) {
    Future<void> submit() => _run('ログインしています…',
        () => loginWithPassword(client, _user.text, _password.text));
    return [
      const Divider(height: 24),
      TextField(
        key: const Key('login.user'),
        controller: _user,
        enabled: !_busy,
        decoration: const InputDecoration(
          hintText: 'ユーザー名（@user:server も可）',
          prefixIcon: Icon(Icons.alternate_email, size: 18),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        key: const Key('login.password'),
        controller: _password,
        enabled: !_busy,
        obscureText: true,
        decoration: const InputDecoration(
          hintText: 'パスワード',
          prefixIcon: Icon(Icons.lock_outline, size: 18),
        ),
        onSubmitted: (_) => submit(),
      ),
      const SizedBox(height: 14),
      FilledButton(
        key: const Key('login.submit'),
        onPressed: _busy ? null : submit,
        child: const Text('ログイン'),
      ),
    ];
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: const BoxDecoration(
            gradient: MvColors.accentGradient,
            borderRadius: MvRadius.brXl,
          ),
          alignment: Alignment.center,
          child: const Icon(Icons.graphic_eq, color: MvColors.onAccent, size: 30),
        ),
        const SizedBox(height: 14),
        const Text(AppConfig.appName,
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: MvColors.textStrong)),
        const SizedBox(height: 4),
        const Text('Matrix のチャットと音声通話', style: MvText.dim),
      ],
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: const BoxDecoration(
          color: MvColors.dangerSurface,
          borderRadius: MvRadius.brLg,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline, size: 18, color: MvColors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message,
                  style: const TextStyle(color: MvColors.text, fontSize: 12.5)),
            ),
          ],
        ),
      );
}
