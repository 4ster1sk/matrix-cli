// 設定画面（アカウント・暗号化・チャット・言語・音声・カメラ・画面共有・通知・ログアウト）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n.dart';
import '../../app/theme.dart';
import '../../app/widgets/mv_card.dart';
import '../../l10n/generated/app_localizations.dart';
import '../voice/ui/camera_settings_page.dart';
import '../voice/ui/screen_share_settings_page.dart';
import '../voice/ui/voice_settings_page.dart';
import '../voice/voice_providers.dart';
import 'settings_about_section.dart';
import 'settings_account_section.dart';
import 'settings_chat_section.dart';
import 'settings_notification_section.dart';

export 'settings_account_section.dart' show confirmLogout;

Future<void> openSettings(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));

enum _Section {
  account,
  security,
  chat,
  language,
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
                  backgroundColor: MvColors.base,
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
      backgroundColor: MvColors.base,
      appBar: AppBar(
        title: Text(l10n.settingsTitle),
        backgroundColor: MvColors.base,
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
    _Section.account => const SettingsAccountSection(),
    _Section.security => const SettingsSecuritySection(),
    _Section.chat => const SettingsChatSection(),
    _Section.language => const SettingsLanguageSection(),
    _Section.voice => const VoiceSettingsPage(embedded: true),
    _Section.camera => const CameraSettingsPage(embedded: true),
    _Section.screenShare => const ScreenShareSettingsPage(embedded: true),
    _Section.notifications => const SettingsNotificationSection(),
    _Section.about => const SettingsAboutSection(),
  };
}

String _titleOf(AppLocalizations l10n, _Section s) => switch (s) {
  _Section.account => l10n.settingsSectionAccount,
  _Section.security => l10n.settingsSectionSecurity,
  _Section.chat => l10n.settingsSectionChat,
  _Section.language => l10n.settingsSectionLanguage,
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
              selectedTileColor: MvColors.accentSurface,
              selectedColor: MvColors.accentText,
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
