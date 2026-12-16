// アプリのルート。ログイン状態と暗号化の設定状態で画面を切り替える。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../core/app_config.dart';
import '../core/client_manager.dart';
import '../features/auth/login_page.dart';
import '../features/e2ee/bootstrap_wizard.dart';
import '../features/e2ee/key_backup.dart';
import '../features/e2ee/uia_handler.dart';
import '../features/e2ee/verification_dialog.dart';
import '../features/voice/voice_providers.dart';
import '../l10n/generated/app_localizations.dart';
import 'l10n.dart';
import 'responsive_shell.dart';
import 'session_reset.dart';
import 'theme.dart';
import 'theme/theme_settings.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

class MatrixVoiceApp extends ConsumerWidget {
  const MatrixVoiceApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // ロケール設定の変更で再構築する（実際のロケールは下の provider で解決）。
    ref.watch(localeSettingsProvider);
    final locale = ref.watch(effectiveLocaleProvider);
    // テーマ設定の変更で再構築する。読み込み中は既定（システム追従 + グリーン）。
    final themeSettings =
        ref.watch(themeSettingsProvider).value ?? const ThemeSettings();
    final themeDefinition = resolveThemeDefinition(themeSettings);
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: buildMvTheme(themeDefinition.light),
      darkTheme: buildMvTheme(themeDefinition.dark),
      themeMode: themeSettings.mode.toThemeMode(),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      navigatorKey: rootNavigatorKey,
      scaffoldMessengerKey: rootMessengerKey,
      home: const _AuthGate(),
    );
  }
}

class _AuthGate extends ConsumerWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(loginStateProvider, (prev, next) {
      final wasLoggedIn = prev?.value == LoginState.loggedIn;
      final nextState = next.value;
      if (wasLoggedIn && nextState == LoginState.loggedOut) {
        rootNavigatorKey.currentState?.popUntil((r) => r.isFirst);
        resetSessionProviders(ref.container);
      } else if (!wasLoggedIn && nextState == LoginState.loggedIn) {
        ref.invalidate(cryptoSetupInfoProvider);
      }
    });
    final login = ref.watch(loginStateProvider);
    return switch (login) {
      AsyncData(value: LoginState.loggedIn) => const _ClientListeners(
        child: _E2eeGate(),
      ),
      AsyncData() => const LoginPage(),
      AsyncError(:final error) => Scaffold(
        body: SafeArea(child: Center(child: Text('$error'))),
      ),
      _ => const _Splash(),
    };
  }
}

/// ログイン直後、このデバイスの暗号化が未設定なら設定ウィザードを出す。
class _E2eeGate extends ConsumerWidget {
  const _E2eeGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skipped = ref.watch(e2eeSetupSkippedProvider);
    if (skipped) return const ResponsiveShell();
    final info = ref.watch(cryptoSetupInfoProvider);
    return switch (info) {
      AsyncData(value: final s)
          when s.status == CryptoSetupStatus.ready ||
              s.status == CryptoSetupStatus.unavailable =>
        const ResponsiveShell(),
      AsyncData(value: final s) => BootstrapWizard(info: s),
      // 状態の取得に失敗してもチャットは使えるようにする。
      AsyncError() => const ResponsiveShell(),
      _ => _Splash(label: context.l10n.appSyncing),
    };
  }
}

/// UIA と、他デバイスからの検証リクエストを受け付ける。
class _ClientListeners extends ConsumerStatefulWidget {
  const _ClientListeners({required this.child});
  final Widget child;

  @override
  ConsumerState<_ClientListeners> createState() => _ClientListenersState();
}

class _ClientListenersState extends ConsumerState<_ClientListeners> {
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _cryptoRefreshTimer;
  bool _loadedBackupKeys = false;

  Future<void> _maybeLoadBackupKeys(Client client) async {
    if (_loadedBackupKeys) return;
    final keyManager = client.encryption?.keyManager;
    if (keyManager == null || !keyManager.enabled) return;
    if (!await keyManager.isCached()) return;
    _loadedBackupKeys = true;
    try {
      await keyManager.loadAllKeys();
    } catch (_) {
      _loadedBackupKeys = false;
    }
  }

  void _scheduleCryptoRefresh() {
    _cryptoRefreshTimer?.cancel();
    _cryptoRefreshTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      ref.invalidate(cryptoSetupInfoProvider);
      unawaited(_maybeLoadBackupKeys(ref.read(clientProvider)));
    });
  }

  @override
  void initState() {
    super.initState();
    final client = ref.read(clientProvider);
    _subs.add(
      client.onUiaRequest.stream.listen((uia) {
        final ctx = rootNavigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          unawaited(handleUiaRequest(ctx, client, uia));
        }
      }),
    );
    _subs.add(
      client.onKeyVerificationRequest.stream.listen((request) {
        final ctx = rootNavigatorKey.currentContext;
        if (ctx == null || !ctx.mounted) return;
        unawaited(
          showVerificationDialog(ctx, request).then((ok) {
            if (!ok) return;
            ref.invalidate(cryptoSetupInfoProvider);
            final keyManager = client.encryption?.keyManager;
            if (keyManager != null) {
              unawaited(keyManager.loadAllKeys().catchError((Object _) {}));
            }
          }),
        );
      }),
    );
    _subs.add(
      cryptoStateChanges(client).listen((change) {
        final current = ref.read(cryptoSetupInfoProvider).value?.status;
        if (shouldRefreshCryptoState(change, current)) {
          _scheduleCryptoRefresh();
        } else {
          unawaited(_maybeLoadBackupKeys(client));
        }
      }),
    );
  }

  @override
  void dispose() {
    _cryptoRefreshTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 音声・配信設定の読み込みと PTT の登録を常駐させる。
    ref.watch(voiceRuntimeProvider);
    return widget.child;
  }
}

class _Splash extends StatelessWidget {
  const _Splash({this.label});
  final String? label;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.mvColors.background,
    // AppBar がないため status bar / ナビゲーションバーの両方を避ける。
    body: SafeArea(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox.square(
              dimension: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            if (label != null) ...[
              const SizedBox(height: 14),
              Text(label!, style: context.mvText.dim),
            ],
          ],
        ),
      ),
    ),
  );
}
