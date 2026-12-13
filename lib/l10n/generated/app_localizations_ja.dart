// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appSyncing => '同期しています…';

  @override
  String get commonCancel => 'キャンセル';

  @override
  String get commonSave => '保存';

  @override
  String get sendKeyEnterLabel => 'Enter で送信';

  @override
  String get sendKeyEnterDescription => 'Enter で送信、Shift+Enter で改行（既定）';

  @override
  String get sendKeyCtrlEnterLabel => 'Ctrl+Enter で送信';

  @override
  String get sendKeyCtrlEnterDescription =>
      'Ctrl+Enter（macOS では Cmd+Enter）で送信、Enter で改行';

  @override
  String get sendKeyShiftEnterLabel => 'Shift+Enter で送信';

  @override
  String get sendKeyShiftEnterDescription => 'Shift+Enter で送信、Enter で改行';

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsSectionAccount => 'アカウント';

  @override
  String get settingsSectionSecurity => '暗号化とデバイス';

  @override
  String get settingsSectionChat => 'チャット';

  @override
  String get settingsSectionLanguage => '言語';

  @override
  String get settingsSectionVoice => '音声';

  @override
  String get settingsSectionNotifications => '通知';

  @override
  String get settingsSectionAbout => 'このアプリについて';

  @override
  String get settingsLogoutConfirmTitle => 'ログアウトしますか？';

  @override
  String get settingsLogoutConfirmBody =>
      'リカバリーキーを保存していない場合、暗号化されたメッセージが読めなくなることがあります。';

  @override
  String get settingsLogoutAction => 'ログアウト';

  @override
  String settingsLogoutFailed(String error) {
    return 'ログアウトできませんでした: $error';
  }

  @override
  String settingsAccountDevice(String deviceName, String deviceId) {
    return 'デバイス: $deviceName ($deviceId)';
  }

  @override
  String get settingsAccountDisplayName => '表示名';

  @override
  String get settingsAccountDisplayNameChanged => '変更しました';

  @override
  String get settingsAccountDisplayNameChangeFailed => '表示名を変更できませんでした';

  @override
  String get settingsSecurityReadyWithBackup => 'このデバイスは検証済みで、鍵のバックアップが有効です';

  @override
  String get settingsSecurityReadyNoBackup => 'このデバイスは検証済みです（鍵のバックアップは未設定）';

  @override
  String get settingsSecurityUnverified => 'このデバイスは未検証です';

  @override
  String get settingsSecurityNotInitialized => '暗号化の鍵がまだ設定されていません';

  @override
  String get settingsSecurityUnavailable => '暗号化ライブラリを読み込めません';

  @override
  String get settingsSecurityChecking => '確認しています…';

  @override
  String get settingsSecuritySetup => '設定する';

  @override
  String get settingsSecurityVerifyOtherDevice => '他のデバイスを検証';

  @override
  String get settingsSecurityOwnDevices => '自分のデバイス';

  @override
  String get settingsSecurityThisDevice => '（このデバイス）';

  @override
  String get settingsSecurityVerify => '検証';

  @override
  String get settingsSecurityVerifyStartFailed => '検証を開始できませんでした';

  @override
  String get settingsChatSendKeyTitle => 'メッセージ送信キー';

  @override
  String get settingsChatImeNote => '日本語などの IME 変換中は、変換確定の Enter で送信されません。';

  @override
  String get settingsLanguageTitle => '言語';

  @override
  String get settingsLanguageDescription =>
      '表示言語を選択します。システムに従う場合は OS の設定が使われます。';

  @override
  String get settingsLanguageSystem => 'システムに従う';

  @override
  String get settingsLanguageSystemSub => 'システムの言語設定に従います';

  @override
  String get settingsNotificationsShow => '通知を表示';

  @override
  String get settingsNotificationsShowSub => '新着メッセージをデスクトップ / 端末の通知で知らせます';

  @override
  String get settingsNotificationsMentionsOnly => 'メンションと DM だけ';

  @override
  String get settingsNotificationsMentionsOnlySub =>
      'グループのチャンネルは @メンションされたときだけ通知します';

  @override
  String get settingsNotificationsSound => '通知音';

  @override
  String get settingsNotificationsSoundSub => '通知と一緒に音を鳴らします';

  @override
  String get settingsNotificationsCloseToTray => '閉じるとトレイに格納';

  @override
  String get settingsNotificationsCloseToTraySub =>
      'ウィンドウを閉じてもアプリと通話を続けます（終了はトレイのメニューから）';

  @override
  String get settingsNotificationsFocusedNote => '表示中のチャンネルにフォーカスがあるときは通知しません。';

  @override
  String get settingsAboutDescription => 'Discord 風の Matrix クライアント（チャット・音声通話）。';

  @override
  String get settingsAboutLicense => 'ライセンス: AGPL-3.0-or-later';

  @override
  String get settingsAboutCredits =>
      'matrix Dart SDK（AGPL-3.0）、livekit_client（Apache-2.0）ほかを使用しています。';

  @override
  String get settingsAboutOpenSourceLicenses => 'オープンソースライセンス';
}
