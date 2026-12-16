import 'dart:async';

// 設定画面（アカウント・暗号化・チャット・言語・音声・カメラ・画面共有・通知・ログアウト）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../app/app.dart';
import '../../app/l10n.dart';
import '../../app/session_reset.dart';
import '../../app/theme.dart';
import '../../app/theme/theme_editor_page.dart';
import '../../app/theme/theme_file.dart';
import '../../app/theme/theme_ids.dart';
import '../../app/theme/theme_settings.dart';
import '../../app/ui_action.dart';
import '../../app/widgets/mv_avatar.dart';
import '../../app/widgets/mv_card.dart';
import '../../core/app_config.dart';
import '../../core/client_manager.dart';
import '../../core/logging.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../platform/desktop_shell.dart';
import '../../platform/notification_settings.dart';
import '../chat/chat_settings.dart';
import '../e2ee/bootstrap_wizard.dart';
import '../e2ee/key_backup.dart';
import '../e2ee/verification_dialog.dart';
import '../update/update_banner.dart';
import '../update/update_checker.dart';
import '../update/update_providers.dart';
import '../voice/ui/camera_settings_page.dart';
import '../voice/ui/screen_share_settings_page.dart';
import '../voice/ui/voice_settings_page.dart';
import '../voice/voice_providers.dart';

Future<void> openSettings(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));

Future<void> confirmLogout(BuildContext context, Client client) async {
  final l10n = context.l10n;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.settingsLogoutConfirmTitle),
      content: Text(l10n.settingsLogoutConfirmBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: context.mvColors.danger,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.settingsLogoutAction),
        ),
      ],
    ),
  );
  if (ok != true) return;
  if (!context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await performLogout(
      container: container,
      client: client,
      resetProviders: false,
    );
    if (!client.isLogged()) {
      rootNavigatorKey.currentState?.popUntil((r) => r.isFirst);
    }
  } catch (e, s) {
    log('auth').warning('ログアウトに失敗しました', e, s);
    rootMessengerKey.currentState?.showSnackBar(
      SnackBar(content: Text(l10n.settingsLogoutFailed('$e'))),
    );
  }
}

enum _Section {
  account,
  security,
  chat,
  language,
  theme,
  voice,
  camera,
  screenShare,
  notifications,
  about,
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  _Section _section = _Section.account;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    // カメラは Android / iOS、画面共有は Linux / Windows でのみ意味があるため、
    // 非対応プラットフォームでは節ごと隠す。
    final showCamera = ref.watch(voiceCameraUiSupportedProvider);
    final showScreenShare = ref.watch(voiceScreenShareUiSupportedProvider);
    bool isSupported(_Section s) => switch (s) {
      _Section.camera => showCamera,
      _Section.screenShare => showScreenShare,
      _ => true,
    };
    final sections = [
      for (final s in _Section.values)
        if (isSupported(s)) s,
    ];
    final nav = _Nav(
      selected: _section,
      sections: sections,
      onSelect: (s) {
        setState(() => _section = s);
        if (!wide) {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (routeContext) => Scaffold(
                appBar: AppBar(
                  title: Text(_titleOf(routeContext.l10n, s)),
                  backgroundColor: context.mvColors.base,
                ),
                // AppBar が status bar 分を処理するので上は詰めない。
                // 各セクションの ListView は明示 padding を使うため、
                // ナビゲーションバーの下に隠れないようここで一括して回避する。
                body: SafeArea(top: false, child: _content(s)),
              ),
            ),
          );
        }
      },
    );
    return Scaffold(
      backgroundColor: context.mvColors.base,
      appBar: AppBar(
        title: Text(l10n.settingsTitle),
        backgroundColor: context.mvColors.base,
        surfaceTintColor: Colors.transparent,
      ),
      body: SafeArea(
        top: false,
        child: wide
            ? Padding(
                padding: const EdgeInsets.all(MvSize.gap),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 220,
                      child: MvCard(shadow: false, child: nav),
                    ),
                    const SizedBox(width: MvSize.gap),
                    Expanded(
                      child: MvCard(shadow: false, child: _content(_section)),
                    ),
                  ],
                ),
              )
            : nav,
      ),
    );
  }

  Widget _content(_Section s) => switch (s) {
    _Section.account => const _AccountSection(),
    _Section.security => const _SecuritySection(),
    _Section.chat => const _ChatSection(),
    _Section.language => const _LanguageSection(),
    _Section.theme => const _ThemeSection(),
    _Section.voice => const VoiceSettingsPage(embedded: true),
    _Section.camera => const CameraSettingsPage(embedded: true),
    _Section.screenShare => const ScreenShareSettingsPage(embedded: true),
    _Section.notifications => const _NotificationSection(),
    _Section.about => const _AboutSection(),
  };
}

String _titleOf(AppLocalizations l10n, _Section s) => switch (s) {
  _Section.account => l10n.settingsSectionAccount,
  _Section.security => l10n.settingsSectionSecurity,
  _Section.chat => l10n.settingsSectionChat,
  _Section.language => l10n.settingsSectionLanguage,
  _Section.theme => l10n.settingsSectionTheme,
  _Section.voice => l10n.settingsSectionVoice,
  _Section.camera => l10n.settingsSectionCamera,
  _Section.screenShare => l10n.settingsSectionScreenShare,
  _Section.notifications => l10n.settingsSectionNotifications,
  _Section.about => l10n.settingsSectionAbout,
};

class _Nav extends StatelessWidget {
  const _Nav({
    required this.selected,
    required this.sections,
    required this.onSelect,
  });
  final _Section selected;

  /// 表示するセクション（非対応プラットフォームの節は含まれない）。
  final List<_Section> sections;
  final ValueChanged<_Section> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    const icons = {
      _Section.account: Icons.person_outline,
      _Section.security: Icons.lock_outline,
      _Section.chat: Icons.chat_bubble_outline,
      _Section.language: Icons.language,
      _Section.theme: Icons.palette_outlined,
      _Section.voice: Icons.mic_none,
      _Section.camera: Icons.videocam_outlined,
      _Section.screenShare: Icons.screen_share_outlined,
      _Section.notifications: Icons.notifications_none,
      _Section.about: Icons.info_outline,
    };
    return Material(
      type: MaterialType.transparency,
      child: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final s in sections)
            ListTile(
              selected: s == selected,
              selectedTileColor: context.mvColors.accentSurface,
              selectedColor: context.mvColors.accentText,
              shape: const RoundedRectangleBorder(borderRadius: MvRadius.brMd),
              leading: Icon(icons[s], size: 20),
              title: Text(
                _titleOf(l10n, s),
                style: const TextStyle(fontSize: 13.5),
              ),
              onTap: () => onSelect(s),
            ),
        ],
      ),
    );
  }
}

/// ラジオ選択のカード（送信キー・表示言語の選択で共用）。
class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.selected,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.tapKey,
  });

  final bool selected;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// タップ対象（InkWell）に付けるテスト用キー。
  final Key? tapKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected
            ? context.mvColors.accentSurface.withValues(alpha: 0.45)
            : context.mvColors.cardRaised,
        shape: RoundedRectangleBorder(
          borderRadius: MvRadius.brLg,
          side: BorderSide(
            color: selected ? context.mvColors.accent : context.mvColors.border,
          ),
        ),
        child: InkWell(
          key: tapKey,
          borderRadius: MvRadius.brLg,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: selected
                      ? context.mvColors.accentBright
                      : context.mvColors.textMuted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: context.mvText.handle),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _AccountSection extends ConsumerStatefulWidget {
  const _AccountSection();

  @override
  ConsumerState<_AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends ConsumerState<_AccountSection> {
  final _name = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final client = ref.watch(clientProvider);
    return FutureBuilder<Profile>(
      future: client.fetchOwnProfile(),
      builder: (context, snap) {
        if (snap.hasData && !_loaded) {
          _loaded = true;
          _name.text = snap.data!.displayName ?? '';
        }
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(
              children: [
                MvAvatar(
                  name: snap.data?.displayName ?? client.userID ?? '?',
                  seed: client.userID ?? '',
                  mxc: snap.data?.avatarUrl,
                  size: 64,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        snap.data?.displayName ?? '',
                        style: context.mvText.header.copyWith(fontSize: 18),
                      ),
                      Text(
                        client.userID ?? '',
                        style: context.mvText.handle.copyWith(fontSize: 12),
                      ),
                      Text(
                        l10n.settingsAccountDevice(
                          client.deviceName ?? '',
                          client.deviceID ?? '',
                        ),
                        style: context.mvText.dim,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              l10n.settingsAccountDisplayName,
              style: context.mvText.section,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: TextField(controller: _name)),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: () => unawaited(
                    runUiAction(
                      context,
                      () async {
                        await client.setProfileField(
                          UserId(client.userID!),
                          'displayname',
                          {'displayname': _name.text.trim()},
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                l10n.settingsAccountDisplayNameChanged,
                              ),
                            ),
                          );
                        }
                      },
                      errorMessage: l10n.settingsAccountDisplayNameChangeFailed,
                    ),
                  ),
                  child: Text(l10n.commonSave),
                ),
              ],
            ),
            const SizedBox(height: 32),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: context.mvColors.danger,
                side: BorderSide(color: context.mvColors.danger),
              ),
              onPressed: () => confirmLogout(context, client),
              icon: const Icon(Icons.logout),
              label: Text(l10n.settingsLogoutAction),
            ),
          ],
        );
      },
    );
  }
}

class _SecuritySection extends ConsumerWidget {
  const _SecuritySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final client = ref.watch(clientProvider);
    final infoAsync = ref.watch(cryptoSetupInfoProvider);
    final info = infoAsync.value;
    final s = info?.status;
    final label = switch (s) {
      CryptoSetupStatus.ready when info!.hasKeyBackup => (
        l10n.settingsSecurityReadyWithBackup,
        context.mvColors.accentBright,
        Icons.verified_user,
      ),
      CryptoSetupStatus.ready => (
        l10n.settingsSecurityReadyNoBackup,
        context.mvColors.accentBright,
        Icons.verified_user,
      ),
      CryptoSetupStatus.needsRestore => (
        l10n.settingsSecurityUnverified,
        context.mvColors.warning,
        Icons.gpp_maybe_outlined,
      ),
      CryptoSetupStatus.notInitialized => (
        l10n.settingsSecurityNotInitialized,
        context.mvColors.warning,
        Icons.gpp_maybe_outlined,
      ),
      CryptoSetupStatus.unavailable => (
        l10n.settingsSecurityUnavailable,
        context.mvColors.danger,
        Icons.error_outline,
      ),
      null => (
        l10n.settingsSecurityChecking,
        context.mvColors.textMuted,
        Icons.hourglass_empty,
      ),
    };
    final devices =
        client.userDeviceKeys[client.userID]?.deviceKeys.values.toList() ?? [];
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Icon(label.$3, color: label.$2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label.$1,
                style: TextStyle(color: label.$2, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (info != null &&
                s != CryptoSetupStatus.ready &&
                s != CryptoSetupStatus.unavailable)
              FilledButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => Dialog(
                    backgroundColor: Colors.transparent,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: BootstrapWizard(info: info, asPage: false),
                    ),
                  ),
                ),
                child: Text(l10n.settingsSecuritySetup),
              ),
            if (s == CryptoSetupStatus.ready)
              OutlinedButton(
                onPressed: () async {
                  try {
                    final ok = await startSelfVerification(context, client);
                    if (ok) ref.invalidate(cryptoSetupInfoProvider);
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('$e')));
                    }
                  }
                },
                child: Text(l10n.settingsSecurityVerifyOtherDevice),
              ),
          ],
        ),
        const SizedBox(height: 28),
        Text(l10n.settingsSecurityOwnDevices, style: context.mvText.section),
        const SizedBox(height: 8),
        for (final d in devices)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              d.verified ? Icons.verified_user : Icons.devices_other,
              color: d.verified
                  ? context.mvColors.accentBright
                  : context.mvColors.textMuted,
            ),
            title: Text(
              d.deviceDisplayName ?? d.deviceId ?? '',
              style: const TextStyle(fontSize: 13.5),
            ),
            subtitle: Text(
              '${d.deviceId}${d.deviceId == client.deviceID ? l10n.settingsSecurityThisDevice : ''}',
              style: context.mvText.handle,
            ),
            trailing: d.verified || d.deviceId == client.deviceID
                ? null
                : TextButton(
                    onPressed: () => unawaited(
                      runUiAction(context, () async {
                        final v = await d.startVerification();
                        if (context.mounted) {
                          final ok = await showVerificationDialog(context, v);
                          if (ok) ref.invalidate(cryptoSetupInfoProvider);
                        }
                      }, errorMessage: l10n.settingsSecurityVerifyStartFailed),
                    ),
                    child: Text(l10n.settingsSecurityVerify),
                  ),
          ),
      ],
    );
  }
}

class _ChatSection extends ConsumerWidget {
  const _ChatSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final s = ref.watch(chatSettingsProvider).value ?? const ChatSettings();
    final n = ref.read(chatSettingsProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(l10n.settingsChatSendKeyTitle, style: context.mvText.section),
        const SizedBox(height: 10),
        for (final mode in SendKeyMode.values)
          _ChoiceCard(
            selected: s.sendKeyMode == mode,
            title: mode.label(l10n),
            subtitle: mode.description(l10n),
            tapKey: Key('settings.sendKey.${mode.name}'),
            onTap: () =>
                unawaited(n.change((cur) => cur.copyWith(sendKeyMode: mode))),
          ),
        const SizedBox(height: 8),
        Text(l10n.settingsChatImeNote, style: context.mvText.dim),
      ],
    );
  }
}

class _LanguageSection extends ConsumerWidget {
  const _LanguageSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final selectedLocale = ref.watch(localeSettingsProvider).value?.locale;
    final n = ref.read(localeSettingsProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(l10n.settingsLanguageTitle, style: context.mvText.section),
        const SizedBox(height: 6),
        Text(l10n.settingsLanguageDescription, style: context.mvText.dim),
        const SizedBox(height: 10),
        _ChoiceCard(
          selected: selectedLocale == null,
          title: l10n.settingsLanguageSystem,
          subtitle: l10n.settingsLanguageSystemSub,
          tapKey: const Key('settings.language.system'),
          onTap: () => unawaited(n.setLocale(null)),
        ),
        for (final locale in AppLocalizations.supportedLocales)
          _ChoiceCard(
            selected: selectedLocale == locale,
            title: localeNativeName(locale),
            tapKey: Key('settings.language.${locale.toLanguageTag()}'),
            onTap: () => unawaited(n.setLocale(locale.toLanguageTag())),
          ),
      ],
    );
  }
}

String _modeTitle(AppLocalizations l10n, MvThemeMode mode) => switch (mode) {
  MvThemeMode.system => l10n.settingsThemeModeSystem,
  MvThemeMode.light => l10n.settingsThemeModeLight,
  MvThemeMode.dark => l10n.settingsThemeModeDark,
};

String _modeSubtitle(AppLocalizations l10n, MvThemeMode mode) => switch (mode) {
  MvThemeMode.system => l10n.settingsThemeModeSystemSub,
  MvThemeMode.light => l10n.settingsThemeModeLightSub,
  MvThemeMode.dark => l10n.settingsThemeModeDarkSub,
};

String _builtinThemeName(AppLocalizations l10n, String id) => switch (id) {
  MvBuiltinThemes.greenId => l10n.settingsThemeBuiltinGreen,
  MvBuiltinThemes.pinkId => l10n.settingsThemeBuiltinPink,
  MvBuiltinThemes.blueId => l10n.settingsThemeBuiltinBlue,
  MvBuiltinThemes.orangeId => l10n.settingsThemeBuiltinOrange,
  MvBuiltinThemes.purpleId => l10n.settingsThemeBuiltinPurple,
  MvBuiltinThemes.grayId => l10n.settingsThemeBuiltinGray,
  _ => id,
};

class _ThemeSection extends ConsumerWidget {
  const _ThemeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings =
        ref.watch(themeSettingsProvider).value ?? const ThemeSettings();
    final notifier = ref.read(themeSettingsProvider.notifier);
    final resolvedBrightness = switch (settings.mode) {
      MvThemeMode.system => MediaQuery.platformBrightnessOf(context),
      MvThemeMode.light => Brightness.light,
      MvThemeMode.dark => Brightness.dark,
    };
    final resolvedLabel = resolvedBrightness == Brightness.dark
        ? l10n.settingsThemeModeDark
        : l10n.settingsThemeModeLight;
    final selectedThemeId = resolveThemeDefinition(settings).id;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(l10n.settingsThemeDescription, style: context.mvText.dim),
        const SizedBox(height: 18),
        Text(l10n.settingsThemeModeTitle, style: context.mvText.section),
        const SizedBox(height: 4),
        Text(
          l10n.settingsThemeModeCurrent(resolvedLabel),
          style: context.mvText.dim,
        ),
        const SizedBox(height: 10),
        for (final mode in MvThemeMode.values)
          _ChoiceCard(
            selected: settings.mode == mode,
            title: _modeTitle(l10n, mode),
            subtitle: _modeSubtitle(l10n, mode),
            tapKey: Key('settings.themeMode.${mode.name}'),
            onTap: () => unawaited(_runUpdate(context, notifier.setMode(mode))),
          ),
        const SizedBox(height: 20),
        Text(l10n.settingsThemeColorTitle, style: context.mvText.section),
        const SizedBox(height: 4),
        Text(l10n.settingsThemeColorDescription, style: context.mvText.dim),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final columns = width >= 560 ? 3 : (width >= 320 ? 2 : 1);
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: MvBuiltinThemes.all.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: 104,
              ),
              itemBuilder: (context, index) {
                final def = MvBuiltinThemes.all[index];
                return _ThemeCard(
                  name: _builtinThemeName(l10n, def.id),
                  palette: resolvedBrightness == Brightness.dark
                      ? def.dark
                      : def.light,
                  selected: selectedThemeId == def.id,
                  tapKey: Key('settings.themeColor.${def.id}'),
                  onTap: () => unawaited(
                    _runUpdate(context, notifier.selectColorTheme(def.id)),
                  ),
                  exportKey: Key('settings.themeExport.${def.id}'),
                  onExport: () => unawaited(_export(context, ref, def)),
                );
              },
            );
          },
        ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(l10n.settingsThemeCustomTitle, style: context.mvText.section),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('settings.themeCustom.import'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => unawaited(_import(context, ref)),
                  icon: const Icon(Icons.file_upload_outlined, size: 16),
                  label: Text(l10n.settingsThemeImport),
                ),
                FilledButton.icon(
                  key: const Key('settings.themeCustom.create'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => unawaited(_openEditor(context)),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(l10n.settingsThemeCreate),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (settings.customThemes.isEmpty)
          Text(l10n.settingsThemeCustomEmpty, style: context.mvText.dim)
        else
          for (final def in settings.customThemes) ...[
            _CustomThemeRow(
              definition: def,
              palette: resolvedBrightness == Brightness.dark
                  ? def.dark
                  : def.light,
              selected: selectedThemeId == def.id,
              onSelect: () => unawaited(
                _runUpdate(context, notifier.selectColorTheme(def.id)),
              ),
              onEdit: () => unawaited(_openEditor(context, initial: def)),
              onExport: () => unawaited(_export(context, ref, def)),
              onDuplicate: () => unawaited(_duplicate(context, ref, def)),
              onDelete: () => unawaited(_delete(context, ref, def)),
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 4),
        Text(l10n.settingsThemeCustomNote, style: context.mvText.dim),
      ],
    );
  }

  void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runUpdate(BuildContext context, Future<bool> update) async {
    final ok = await update;
    if (!ok && context.mounted) {
      _showSnack(context, context.l10n.settingsThemeErrorSaveFailed);
    }
  }

  Future<void> _openEditor(
    BuildContext context, {
    MvThemeDefinition? initial,
  }) async {
    await Navigator.of(context).push<MvThemeDefinition>(
      MaterialPageRoute<MvThemeDefinition>(
        builder: (_) => ThemeEditorPage(initial: initial),
      ),
    );
  }

  Future<void> _duplicate(
    BuildContext context,
    WidgetRef ref,
    MvThemeDefinition def,
  ) async {
    final l10n = context.l10n;
    final settings =
        ref.read(themeSettingsProvider).value ?? const ThemeSettings();
    final rawName = l10n.settingsThemeCopyName(def.name);
    String name;
    if (rawName.runes.length <= 40) {
      name = rawName;
    } else {
      final suffix = l10n.settingsThemeCopyName('');
      final maxBase = 40 - suffix.runes.length;
      final base = maxBase > 0
          ? String.fromCharCodes(def.name.runes.take(maxBase))
          : '';
      name = '$base$suffix';
    }
    final id = generateCustomThemeId(
      name: name,
      existingIds: existingThemeIds(settings),
    );
    final copy = def.copyWith(id: id, name: name);
    final notifier = ref.read(themeSettingsProvider.notifier);
    final ok = await notifier.upsertAndSelectCustomTheme(copy);
    if (!ok && context.mounted) {
      _showSnack(context, context.l10n.settingsThemeErrorSaveFailed);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    MvThemeDefinition def,
  ) async {
    final l10n = context.l10n;
    final colors = context.mvColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.settingsThemeDeleteConfirmTitle),
        content: Text(l10n.settingsThemeDeleteConfirmBody(def.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            key: const Key('settings.themeCustom.deleteConfirm'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.settingsThemeDelete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final deleted = await ref
        .read(themeSettingsProvider.notifier)
        .deleteCustomTheme(def.id);
    if (!deleted && context.mounted) {
      _showSnack(context, context.l10n.settingsThemeErrorSaveFailed);
    }
  }

  Future<void> _export(
    BuildContext context,
    WidgetRef ref,
    MvThemeDefinition def,
  ) async {
    final l10n = context.l10n;
    final result = await ref
        .read(themeFileServiceProvider)
        .exportTheme(def, dialogTitle: l10n.settingsThemeExportDialogTitle);
    if (!context.mounted) return;
    if (result.canceled) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (result.isSuccess) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(l10n.settingsThemeExportSuccess(themeFileName(def.id))),
        ),
      );
    } else {
      final error = formatThemeFileError(
        l10n,
        result.errorKind ?? ThemeFileErrorKind.writeFailed,
      );
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.settingsThemeExportFailed(error))),
      );
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final result = await ref
        .read(themeFileServiceProvider)
        .importTheme(dialogTitle: l10n.settingsThemeImportDialogTitle);
    if (result == null) return;
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!result.isSuccess) {
      final error = formatThemeFileError(
        l10n,
        result.errorKind ?? ThemeFileErrorKind.invalidStructure,
      );
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.settingsThemeImportFailed(error))),
      );
      return;
    }
    final notifier = ref.read(themeSettingsProvider.notifier);
    final imported = await notifier.importCustomTheme(result.definition!);
    if (!context.mounted) return;
    if (imported == null) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            l10n.settingsThemeImportFailed(l10n.settingsThemeErrorSaveFailed),
          ),
        ),
      );
      return;
    }
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.settingsThemeImportSuccess(imported.name))),
    );
  }
}

class _CustomThemeRow extends StatelessWidget {
  const _CustomThemeRow({
    required this.definition,
    required this.palette,
    required this.selected,
    required this.onSelect,
    required this.onEdit,
    required this.onExport,
    required this.onDuplicate,
    required this.onDelete,
  });

  final MvThemeDefinition definition;
  final MvPalette palette;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback onEdit;
  final VoidCallback onExport;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.mvColors;
    final l10n = context.l10n;
    Widget menuItem(IconData icon, String label, {bool danger = false}) => Row(
      children: [
        Icon(icon, size: 17, color: danger ? colors.danger : colors.textMuted),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: danger ? colors.danger : colors.text,
          ),
        ),
      ],
    );
    return Material(
      color: selected
          ? colors.accentSurface.withValues(alpha: 0.45)
          : colors.cardRaised,
      shape: RoundedRectangleBorder(
        borderRadius: MvRadius.brLg,
        side: BorderSide(color: selected ? colors.accent : colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: Key('settings.themeColor.${definition.id}'),
              onTap: onSelect,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Row(
                  children: [
                    Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: selected ? colors.accentBright : colors.textMuted,
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 52,
                      height: 34,
                      child: _ThemeSwatch(palette: palette),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            definition.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: selected ? colors.accentText : colors.text,
                            ),
                          ),
                          Text(
                            l10n.settingsThemeCustomMeta,
                            style: context.mvText.handle,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: Key('settings.themeCustom.menu.${definition.id}'),
            icon: Icon(Icons.more_vert, size: 18, color: colors.textMuted),
            onSelected: (value) => switch (value) {
              'edit' => onEdit(),
              'export' => onExport(),
              'duplicate' => onDuplicate(),
              'delete' => onDelete(),
              _ => null,
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                key: Key('settings.themeCustom.edit.${definition.id}'),
                value: 'edit',
                child: menuItem(Icons.edit_outlined, l10n.settingsThemeEdit),
              ),
              PopupMenuItem(
                key: Key('settings.themeCustom.export.${definition.id}'),
                value: 'export',
                child: menuItem(
                  Icons.file_download_outlined,
                  l10n.settingsThemeExport,
                ),
              ),
              PopupMenuItem(
                key: Key('settings.themeCustom.duplicate.${definition.id}'),
                value: 'duplicate',
                child: menuItem(
                  Icons.copy_outlined,
                  l10n.settingsThemeDuplicate,
                ),
              ),
              PopupMenuItem(
                key: Key('settings.themeCustom.delete.${definition.id}'),
                value: 'delete',
                child: menuItem(
                  Icons.delete_outline,
                  l10n.settingsThemeDelete,
                  danger: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.name,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.tapKey,
    required this.exportKey,
    required this.onExport,
  });

  final String name;
  final MvPalette palette;
  final bool selected;
  final VoidCallback onTap;
  final Key tapKey;
  final Key exportKey;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final colors = context.mvColors;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? colors.accentSurface.withValues(alpha: 0.45)
            : colors.cardRaised,
        shape: RoundedRectangleBorder(
          borderRadius: MvRadius.brLg,
          side: BorderSide(color: selected ? colors.accent : colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: tapKey,
          borderRadius: MvRadius.brLg,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _ThemeSwatch(palette: palette)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: selected ? colors.accentText : colors.text,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 2),
                      Icon(
                        Icons.check_circle,
                        size: 14,
                        color: colors.accentBright,
                      ),
                    ],
                    IconButton(
                      key: exportKey,
                      tooltip: context.l10n.settingsThemeExport,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 24,
                        height: 24,
                      ),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.file_download_outlined,
                        size: 15,
                        color: selected ? colors.accentText : colors.textMuted,
                      ),
                      onPressed: onExport,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({required this.palette});

  final MvPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 80;
        return Container(
          decoration: BoxDecoration(
            color: p.background,
            borderRadius: MvRadius.brSm,
            border: Border.all(color: p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: compact
              ? Row(
                  children: [
                    Expanded(child: ColoredBox(color: p.background)),
                    Expanded(child: ColoredBox(color: p.card)),
                    Expanded(child: ColoredBox(color: p.accent)),
                    Expanded(child: ColoredBox(color: p.accentBright)),
                  ],
                )
              : Row(
                  children: [
                    Container(width: 20, color: p.card),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 22,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: p.accent,
                                    borderRadius: MvRadius.brPill,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Container(
                                  width: 10,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: p.accentBright,
                                    borderRadius: MvRadius.brPill,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Container(
                              width: 32,
                              height: 7,
                              decoration: BoxDecoration(
                                color: p.card,
                                borderRadius: MvRadius.brSm,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          AppConfig.appName,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(l10n.settingsAboutDescription, style: context.mvText.dim),
        const SizedBox(height: 16),
        const _UpdateCard(),
        const SizedBox(height: 16),
        Text(l10n.settingsAboutLicense, style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 4),
        Text(l10n.settingsAboutCredits, style: context.mvText.dim),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: () => showLicensePage(
            context: context,
            applicationName: AppConfig.appName,
          ),
          child: Text(l10n.settingsAboutOpenSourceLicenses),
        ),
      ],
    );
  }
}

/// このアプリのビルドと、新しいビルドの確認。
class _UpdateCard extends ConsumerWidget {
  const _UpdateCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final info = ref.watch(buildInfoProvider);
    final settings =
        ref.watch(updateSettingsProvider).value ?? const UpdateSettings();
    final status = ref.watch(updateCheckProvider);
    final latest = status.latest;
    final newer = latest != null && isNewerBuild(info, latest) ? latest : null;

    String statusText() {
      if (!info.isCiBuild) return l10n.settingsUpdateStatusDevBuild;
      if (!settings.enabled) return l10n.settingsUpdateStatusDisabled;
      if (status.checking) return l10n.settingsUpdateStatusChecking;
      if (status.error case final err?) {
        return l10n.settingsUpdateStatusFailed(formatUpdateError(err, l10n));
      }
      if (status.checkedAt == null) return l10n.settingsUpdateStatusUnchecked;
      if (newer != null) {
        return l10n.settingsUpdateStatusAvailable(
          newer.buildNumber,
          newer.shortSha,
        );
      }
      return l10n.settingsUpdateStatusUpToDate;
    }

    return MvCard(
      shadow: false,
      color: context.mvColors.cardRaised,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.label(l10n),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      l10n.settingsUpdateDescription,
                      style: context.mvText.handle,
                    ),
                  ],
                ),
              ),
              Switch(
                value: settings.enabled,
                onChanged: info.isCiBuild
                    ? (v) => unawaited(
                        ref
                            .read(updateSettingsProvider.notifier)
                            .change((s) => s.copyWith(enabled: v)),
                      )
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(statusText(), style: context.mvText.dim),
          if (info.isCiBuild && settings.enabled) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: status.checking
                      ? null
                      : () => unawaited(
                          ref.read(updateCheckProvider.notifier).check(),
                        ),
                  child: Text(l10n.settingsUpdateCheckNow),
                ),
                if (newer != null)
                  FilledButton(
                    onPressed: () => unawaited(openBuildPage(newer)),
                    child: Text(l10n.updateOpenDownloadPage),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NotificationSection extends ConsumerWidget {
  const _NotificationSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final s =
        ref.watch(notificationSettingsProvider).value ??
        const NotificationSettings();
    final n = ref.read(notificationSettingsProvider.notifier);
    Widget toggle(
      String title,
      String sub,
      bool value,
      NotificationSettings Function(bool) f, {
      bool enabled = true,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MvCard(
        shadow: false,
        color: context.mvColors.cardRaised,
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      color: enabled ? null : context.mvColors.textMuted,
                    ),
                  ),
                  Text(sub, style: context.mvText.handle),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: enabled
                  ? (v) => unawaited(n.change((_) => f(v)))
                  : null,
            ),
          ],
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        toggle(
          l10n.settingsNotificationsShow,
          l10n.settingsNotificationsShowSub,
          s.enabled,
          (v) => s.copyWith(enabled: v),
        ),
        toggle(
          l10n.settingsNotificationsMentionsOnly,
          l10n.settingsNotificationsMentionsOnlySub,
          s.mentionsAndDmsOnly,
          (v) => s.copyWith(mentionsAndDmsOnly: v),
          enabled: s.enabled,
        ),
        toggle(
          l10n.settingsNotificationsSound,
          l10n.settingsNotificationsSoundSub,
          s.playSound,
          (v) => s.copyWith(playSound: v),
          enabled: s.enabled,
        ),
        if (isDesktop)
          toggle(
            l10n.settingsNotificationsCloseToTray,
            l10n.settingsNotificationsCloseToTraySub,
            s.closeToTray,
            (v) => s.copyWith(closeToTray: v),
          ),
        const SizedBox(height: 8),
        Text(l10n.settingsNotificationsFocusedNote, style: context.mvText.dim),
      ],
    );
  }
}
