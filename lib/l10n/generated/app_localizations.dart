import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ja.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('ja')];

  /// No description provided for @appSyncing.
  ///
  /// In ja, this message translates to:
  /// **'同期しています…'**
  String get appSyncing;

  /// No description provided for @commonCancel.
  ///
  /// In ja, this message translates to:
  /// **'キャンセル'**
  String get commonCancel;

  /// No description provided for @commonSave.
  ///
  /// In ja, this message translates to:
  /// **'保存'**
  String get commonSave;

  /// No description provided for @sendKeyEnterLabel.
  ///
  /// In ja, this message translates to:
  /// **'Enter で送信'**
  String get sendKeyEnterLabel;

  /// No description provided for @sendKeyEnterDescription.
  ///
  /// In ja, this message translates to:
  /// **'Enter で送信、Shift+Enter で改行（既定）'**
  String get sendKeyEnterDescription;

  /// No description provided for @sendKeyCtrlEnterLabel.
  ///
  /// In ja, this message translates to:
  /// **'Ctrl+Enter で送信'**
  String get sendKeyCtrlEnterLabel;

  /// No description provided for @sendKeyCtrlEnterDescription.
  ///
  /// In ja, this message translates to:
  /// **'Ctrl+Enter（macOS では Cmd+Enter）で送信、Enter で改行'**
  String get sendKeyCtrlEnterDescription;

  /// No description provided for @sendKeyShiftEnterLabel.
  ///
  /// In ja, this message translates to:
  /// **'Shift+Enter で送信'**
  String get sendKeyShiftEnterLabel;

  /// No description provided for @sendKeyShiftEnterDescription.
  ///
  /// In ja, this message translates to:
  /// **'Shift+Enter で送信、Enter で改行'**
  String get sendKeyShiftEnterDescription;

  /// No description provided for @settingsTitle.
  ///
  /// In ja, this message translates to:
  /// **'設定'**
  String get settingsTitle;

  /// No description provided for @settingsSectionAccount.
  ///
  /// In ja, this message translates to:
  /// **'アカウント'**
  String get settingsSectionAccount;

  /// No description provided for @settingsSectionSecurity.
  ///
  /// In ja, this message translates to:
  /// **'暗号化とデバイス'**
  String get settingsSectionSecurity;

  /// No description provided for @settingsSectionChat.
  ///
  /// In ja, this message translates to:
  /// **'チャット'**
  String get settingsSectionChat;

  /// No description provided for @settingsSectionLanguage.
  ///
  /// In ja, this message translates to:
  /// **'言語'**
  String get settingsSectionLanguage;

  /// No description provided for @settingsSectionVoice.
  ///
  /// In ja, this message translates to:
  /// **'音声'**
  String get settingsSectionVoice;

  /// No description provided for @settingsSectionNotifications.
  ///
  /// In ja, this message translates to:
  /// **'通知'**
  String get settingsSectionNotifications;

  /// No description provided for @settingsSectionAbout.
  ///
  /// In ja, this message translates to:
  /// **'このアプリについて'**
  String get settingsSectionAbout;

  /// No description provided for @settingsLogoutConfirmTitle.
  ///
  /// In ja, this message translates to:
  /// **'ログアウトしますか？'**
  String get settingsLogoutConfirmTitle;

  /// No description provided for @settingsLogoutConfirmBody.
  ///
  /// In ja, this message translates to:
  /// **'リカバリーキーを保存していない場合、暗号化されたメッセージが読めなくなることがあります。'**
  String get settingsLogoutConfirmBody;

  /// No description provided for @settingsLogoutAction.
  ///
  /// In ja, this message translates to:
  /// **'ログアウト'**
  String get settingsLogoutAction;

  /// ログアウト処理が例外で失敗したときのスナックバー
  ///
  /// In ja, this message translates to:
  /// **'ログアウトできませんでした: {error}'**
  String settingsLogoutFailed(String error);

  /// アカウント情報に表示するデバイス名とデバイス ID
  ///
  /// In ja, this message translates to:
  /// **'デバイス: {deviceName} ({deviceId})'**
  String settingsAccountDevice(String deviceName, String deviceId);

  /// No description provided for @settingsAccountDisplayName.
  ///
  /// In ja, this message translates to:
  /// **'表示名'**
  String get settingsAccountDisplayName;

  /// No description provided for @settingsAccountDisplayNameChanged.
  ///
  /// In ja, this message translates to:
  /// **'変更しました'**
  String get settingsAccountDisplayNameChanged;

  /// No description provided for @settingsAccountDisplayNameChangeFailed.
  ///
  /// In ja, this message translates to:
  /// **'表示名を変更できませんでした'**
  String get settingsAccountDisplayNameChangeFailed;

  /// No description provided for @settingsSecurityReadyWithBackup.
  ///
  /// In ja, this message translates to:
  /// **'このデバイスは検証済みで、鍵のバックアップが有効です'**
  String get settingsSecurityReadyWithBackup;

  /// No description provided for @settingsSecurityReadyNoBackup.
  ///
  /// In ja, this message translates to:
  /// **'このデバイスは検証済みです（鍵のバックアップは未設定）'**
  String get settingsSecurityReadyNoBackup;

  /// No description provided for @settingsSecurityUnverified.
  ///
  /// In ja, this message translates to:
  /// **'このデバイスは未検証です'**
  String get settingsSecurityUnverified;

  /// No description provided for @settingsSecurityNotInitialized.
  ///
  /// In ja, this message translates to:
  /// **'暗号化の鍵がまだ設定されていません'**
  String get settingsSecurityNotInitialized;

  /// No description provided for @settingsSecurityUnavailable.
  ///
  /// In ja, this message translates to:
  /// **'暗号化ライブラリを読み込めません'**
  String get settingsSecurityUnavailable;

  /// No description provided for @settingsSecurityChecking.
  ///
  /// In ja, this message translates to:
  /// **'確認しています…'**
  String get settingsSecurityChecking;

  /// No description provided for @settingsSecuritySetup.
  ///
  /// In ja, this message translates to:
  /// **'設定する'**
  String get settingsSecuritySetup;

  /// No description provided for @settingsSecurityVerifyOtherDevice.
  ///
  /// In ja, this message translates to:
  /// **'他のデバイスを検証'**
  String get settingsSecurityVerifyOtherDevice;

  /// No description provided for @settingsSecurityOwnDevices.
  ///
  /// In ja, this message translates to:
  /// **'自分のデバイス'**
  String get settingsSecurityOwnDevices;

  /// No description provided for @settingsSecurityThisDevice.
  ///
  /// In ja, this message translates to:
  /// **'（このデバイス）'**
  String get settingsSecurityThisDevice;

  /// No description provided for @settingsSecurityVerify.
  ///
  /// In ja, this message translates to:
  /// **'検証'**
  String get settingsSecurityVerify;

  /// No description provided for @settingsSecurityVerifyStartFailed.
  ///
  /// In ja, this message translates to:
  /// **'検証を開始できませんでした'**
  String get settingsSecurityVerifyStartFailed;

  /// No description provided for @settingsChatSendKeyTitle.
  ///
  /// In ja, this message translates to:
  /// **'メッセージ送信キー'**
  String get settingsChatSendKeyTitle;

  /// No description provided for @settingsChatImeNote.
  ///
  /// In ja, this message translates to:
  /// **'日本語などの IME 変換中は、変換確定の Enter で送信されません。'**
  String get settingsChatImeNote;

  /// No description provided for @settingsLanguageTitle.
  ///
  /// In ja, this message translates to:
  /// **'言語'**
  String get settingsLanguageTitle;

  /// No description provided for @settingsLanguageDescription.
  ///
  /// In ja, this message translates to:
  /// **'表示言語を選択します。システムに従う場合は OS の設定が使われます。'**
  String get settingsLanguageDescription;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In ja, this message translates to:
  /// **'システムに従う'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsLanguageSystemSub.
  ///
  /// In ja, this message translates to:
  /// **'システムの言語設定に従います'**
  String get settingsLanguageSystemSub;

  /// No description provided for @settingsNotificationsShow.
  ///
  /// In ja, this message translates to:
  /// **'通知を表示'**
  String get settingsNotificationsShow;

  /// No description provided for @settingsNotificationsShowSub.
  ///
  /// In ja, this message translates to:
  /// **'新着メッセージをデスクトップ / 端末の通知で知らせます'**
  String get settingsNotificationsShowSub;

  /// No description provided for @settingsNotificationsMentionsOnly.
  ///
  /// In ja, this message translates to:
  /// **'メンションと DM だけ'**
  String get settingsNotificationsMentionsOnly;

  /// No description provided for @settingsNotificationsMentionsOnlySub.
  ///
  /// In ja, this message translates to:
  /// **'グループのチャンネルは @メンションされたときだけ通知します'**
  String get settingsNotificationsMentionsOnlySub;

  /// No description provided for @settingsNotificationsSound.
  ///
  /// In ja, this message translates to:
  /// **'通知音'**
  String get settingsNotificationsSound;

  /// No description provided for @settingsNotificationsSoundSub.
  ///
  /// In ja, this message translates to:
  /// **'通知と一緒に音を鳴らします'**
  String get settingsNotificationsSoundSub;

  /// No description provided for @settingsNotificationsCloseToTray.
  ///
  /// In ja, this message translates to:
  /// **'閉じるとトレイに格納'**
  String get settingsNotificationsCloseToTray;

  /// No description provided for @settingsNotificationsCloseToTraySub.
  ///
  /// In ja, this message translates to:
  /// **'ウィンドウを閉じてもアプリと通話を続けます（終了はトレイのメニューから）'**
  String get settingsNotificationsCloseToTraySub;

  /// No description provided for @settingsNotificationsFocusedNote.
  ///
  /// In ja, this message translates to:
  /// **'表示中のチャンネルにフォーカスがあるときは通知しません。'**
  String get settingsNotificationsFocusedNote;

  /// No description provided for @settingsAboutDescription.
  ///
  /// In ja, this message translates to:
  /// **'Discord 風の Matrix クライアント（チャット・音声通話）。'**
  String get settingsAboutDescription;

  /// No description provided for @settingsAboutLicense.
  ///
  /// In ja, this message translates to:
  /// **'ライセンス: AGPL-3.0-or-later'**
  String get settingsAboutLicense;

  /// No description provided for @settingsAboutCredits.
  ///
  /// In ja, this message translates to:
  /// **'matrix Dart SDK（AGPL-3.0）、livekit_client（Apache-2.0）ほかを使用しています。'**
  String get settingsAboutCredits;

  /// No description provided for @settingsAboutOpenSourceLicenses.
  ///
  /// In ja, this message translates to:
  /// **'オープンソースライセンス'**
  String get settingsAboutOpenSourceLicenses;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ja'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ja':
      return AppLocalizationsJa();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
