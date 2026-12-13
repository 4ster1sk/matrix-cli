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

  /// No description provided for @shellWelcomeTitle.
  ///
  /// In ja, this message translates to:
  /// **'チャンネルを選んでください'**
  String get shellWelcomeTitle;

  /// No description provided for @shellWelcomeBody.
  ///
  /// In ja, this message translates to:
  /// **'左のサイドバーからチャンネルまたは DM を開きます'**
  String get shellWelcomeBody;

  /// No description provided for @authTagline.
  ///
  /// In ja, this message translates to:
  /// **'Matrix のチャットと音声通話'**
  String get authTagline;

  /// No description provided for @authHomeserverLabel.
  ///
  /// In ja, this message translates to:
  /// **'ホームサーバー'**
  String get authHomeserverLabel;

  /// No description provided for @authHomeserverHelp.
  ///
  /// In ja, this message translates to:
  /// **'matrix.org などの公開サーバー、または自分のサーバーのアドレス'**
  String get authHomeserverHelp;

  /// No description provided for @authContinue.
  ///
  /// In ja, this message translates to:
  /// **'続ける'**
  String get authContinue;

  /// No description provided for @authChange.
  ///
  /// In ja, this message translates to:
  /// **'変更'**
  String get authChange;

  /// No description provided for @authCheckingServer.
  ///
  /// In ja, this message translates to:
  /// **'サーバーを確認しています…'**
  String get authCheckingServer;

  /// No description provided for @authCompleteBrowserLogin.
  ///
  /// In ja, this message translates to:
  /// **'ブラウザでログインを完了してください…'**
  String get authCompleteBrowserLogin;

  /// No description provided for @authLoggingIn.
  ///
  /// In ja, this message translates to:
  /// **'ログインしています…'**
  String get authLoggingIn;

  /// No description provided for @authNoLoginMethod.
  ///
  /// In ja, this message translates to:
  /// **'このサーバーで使えるログイン方式がありません'**
  String get authNoLoginMethod;

  /// No description provided for @authBrowserLogin.
  ///
  /// In ja, this message translates to:
  /// **'ブラウザでログイン'**
  String get authBrowserLogin;

  /// No description provided for @authOauthDescription.
  ///
  /// In ja, this message translates to:
  /// **'OAuth 2.0。パスワードはこのアプリに渡りません（推奨）'**
  String get authOauthDescription;

  /// No description provided for @authSsoLogin.
  ///
  /// In ja, this message translates to:
  /// **'SSO でログイン'**
  String get authSsoLogin;

  /// SSO の ID プロバイダーごとのログインボタン
  ///
  /// In ja, this message translates to:
  /// **'{provider} でログイン'**
  String authSsoProviderLogin(String provider);

  /// No description provided for @authPasswordLogin.
  ///
  /// In ja, this message translates to:
  /// **'パスワードでログイン'**
  String get authPasswordLogin;

  /// No description provided for @authUsernameHint.
  ///
  /// In ja, this message translates to:
  /// **'ユーザー名（@user:server も可）'**
  String get authUsernameHint;

  /// No description provided for @authPasswordHint.
  ///
  /// In ja, this message translates to:
  /// **'パスワード'**
  String get authPasswordHint;

  /// No description provided for @authLoginAction.
  ///
  /// In ja, this message translates to:
  /// **'ログイン'**
  String get authLoginAction;

  /// No description provided for @authErrorForbidden.
  ///
  /// In ja, this message translates to:
  /// **'ユーザー名またはパスワードが違います'**
  String get authErrorForbidden;

  /// No description provided for @authErrorUserDeactivated.
  ///
  /// In ja, this message translates to:
  /// **'このアカウントは無効化されています'**
  String get authErrorUserDeactivated;

  /// No description provided for @authErrorLimitExceeded.
  ///
  /// In ja, this message translates to:
  /// **'試行回数が多すぎます。しばらく待ってからやり直してください'**
  String get authErrorLimitExceeded;

  /// No description provided for @authHomeserverRequired.
  ///
  /// In ja, this message translates to:
  /// **'ホームサーバーを入力してください'**
  String get authHomeserverRequired;

  /// No description provided for @authHomeserverInvalidUrl.
  ///
  /// In ja, this message translates to:
  /// **'URL として解釈できません'**
  String get authHomeserverInvalidUrl;

  /// No description provided for @authPageSuccessTitle.
  ///
  /// In ja, this message translates to:
  /// **'ログインしました'**
  String get authPageSuccessTitle;

  /// ブラウザでログインを終えたあとに表示するページ
  ///
  /// In ja, this message translates to:
  /// **'{appName} に戻ってください。このタブは閉じてかまいません。'**
  String authPageSuccessBody(String appName);

  /// No description provided for @authPageFailureTitle.
  ///
  /// In ja, this message translates to:
  /// **'ログインできませんでした'**
  String get authPageFailureTitle;

  /// No description provided for @authBrowserNoResponse.
  ///
  /// In ja, this message translates to:
  /// **'ブラウザからの応答がありません'**
  String get authBrowserNoResponse;

  /// ブラウザの起動に失敗したときのエラー
  ///
  /// In ja, this message translates to:
  /// **'ブラウザを開けません: {uri}'**
  String authBrowserOpenFailed(String uri);

  /// No description provided for @authMissingAuthCode.
  ///
  /// In ja, this message translates to:
  /// **'認可コードを受け取れませんでした'**
  String get authMissingAuthCode;

  /// No description provided for @authMissingLoginToken.
  ///
  /// In ja, this message translates to:
  /// **'ログイントークンを受け取れませんでした'**
  String get authMissingLoginToken;

  /// チャンネル作成ダイアログのタイトル
  ///
  /// In ja, this message translates to:
  /// **'「{space}」にチャンネルを作成'**
  String spacesCreateChannelTitle(String space);

  /// No description provided for @spacesChannelKindText.
  ///
  /// In ja, this message translates to:
  /// **'テキスト'**
  String get spacesChannelKindText;

  /// No description provided for @spacesChannelKindVoice.
  ///
  /// In ja, this message translates to:
  /// **'ボイス'**
  String get spacesChannelKindVoice;

  /// No description provided for @spacesChannelNameHint.
  ///
  /// In ja, this message translates to:
  /// **'チャンネル名'**
  String get spacesChannelNameHint;

  /// No description provided for @spacesChannelEncrypted.
  ///
  /// In ja, this message translates to:
  /// **'エンドツーエンド暗号化'**
  String get spacesChannelEncrypted;

  /// No description provided for @spacesChannelEncryptionIrreversible.
  ///
  /// In ja, this message translates to:
  /// **'あとから無効にはできません'**
  String get spacesChannelEncryptionIrreversible;

  /// No description provided for @spacesCreate.
  ///
  /// In ja, this message translates to:
  /// **'作成'**
  String get spacesCreate;

  /// チャンネル作成が例外で失敗したときのスナックバー
  ///
  /// In ja, this message translates to:
  /// **'チャンネルを作成できませんでした: {error}'**
  String spacesCreateChannelFailed(String error);

  /// No description provided for @spacesTitle.
  ///
  /// In ja, this message translates to:
  /// **'スペース'**
  String get spacesTitle;

  /// No description provided for @spacesTabCreate.
  ///
  /// In ja, this message translates to:
  /// **'作成する'**
  String get spacesTabCreate;

  /// No description provided for @spacesTabJoin.
  ///
  /// In ja, this message translates to:
  /// **'参加する'**
  String get spacesTabJoin;

  /// No description provided for @spacesNameHint.
  ///
  /// In ja, this message translates to:
  /// **'スペースの名前（例: 開発チーム）'**
  String get spacesNameHint;

  /// No description provided for @spacesJoinHint.
  ///
  /// In ja, this message translates to:
  /// **'#space:matrix.org または https://matrix.to/#/…'**
  String get spacesJoinHint;

  /// No description provided for @spacesJoin.
  ///
  /// In ja, this message translates to:
  /// **'参加'**
  String get spacesJoin;

  /// スペースの作成・参加が失敗したときのスナックバー
  ///
  /// In ja, this message translates to:
  /// **'できませんでした: {error}'**
  String spacesActionFailed(String error);

  /// No description provided for @spacesDmTitle.
  ///
  /// In ja, this message translates to:
  /// **'ダイレクトメッセージ'**
  String get spacesDmTitle;

  /// No description provided for @spacesDmStart.
  ///
  /// In ja, this message translates to:
  /// **'開始'**
  String get spacesDmStart;

  /// No description provided for @spacesDmInvalidUserId.
  ///
  /// In ja, this message translates to:
  /// **'ユーザー ID は @user:server の形式で入力してください'**
  String get spacesDmInvalidUserId;

  /// DM の開始が例外で失敗したときのスナックバー
  ///
  /// In ja, this message translates to:
  /// **'DM を開始できませんでした: {error}'**
  String spacesDmStartFailed(String error);

  /// No description provided for @spacesDefaultTextCategory.
  ///
  /// In ja, this message translates to:
  /// **'テキストチャンネル'**
  String get spacesDefaultTextCategory;

  /// No description provided for @spacesDefaultVoiceCategory.
  ///
  /// In ja, this message translates to:
  /// **'ボイスチャンネル'**
  String get spacesDefaultVoiceCategory;

  /// No description provided for @shellSpaceNotFound.
  ///
  /// In ja, this message translates to:
  /// **'スペースが見つかりません'**
  String get shellSpaceNotFound;

  /// No description provided for @shellSpaceMenu.
  ///
  /// In ja, this message translates to:
  /// **'スペースのメニュー'**
  String get shellSpaceMenu;

  /// No description provided for @shellInviteLink.
  ///
  /// In ja, this message translates to:
  /// **'招待リンク'**
  String get shellInviteLink;

  /// No description provided for @shellClose.
  ///
  /// In ja, this message translates to:
  /// **'閉じる'**
  String get shellClose;

  /// No description provided for @shellLeaveSpaceFailed.
  ///
  /// In ja, this message translates to:
  /// **'スペースから退出できませんでした'**
  String get shellLeaveSpaceFailed;

  /// No description provided for @shellCreateTextChannel.
  ///
  /// In ja, this message translates to:
  /// **'テキストチャンネルを作成'**
  String get shellCreateTextChannel;

  /// No description provided for @shellCreateVoiceChannel.
  ///
  /// In ja, this message translates to:
  /// **'ボイスチャンネルを作成'**
  String get shellCreateVoiceChannel;

  /// No description provided for @shellLeaveSpace.
  ///
  /// In ja, this message translates to:
  /// **'スペースから退出'**
  String get shellLeaveSpace;

  /// No description provided for @shellJoinChannelFailed.
  ///
  /// In ja, this message translates to:
  /// **'チャンネルに参加できませんでした'**
  String get shellJoinChannelFailed;

  /// No description provided for @shellJoin.
  ///
  /// In ja, this message translates to:
  /// **'参加'**
  String get shellJoin;

  /// ボイスチャンネルの参加人数
  ///
  /// In ja, this message translates to:
  /// **'{count}人'**
  String shellParticipantCount(int count);

  /// No description provided for @shellSpeaking.
  ///
  /// In ja, this message translates to:
  /// **'発話中'**
  String get shellSpeaking;

  /// No description provided for @shellHome.
  ///
  /// In ja, this message translates to:
  /// **'ホーム'**
  String get shellHome;

  /// ホームの招待セクション見出し
  ///
  /// In ja, this message translates to:
  /// **'招待 — {count}'**
  String shellInviteSection(int count);

  /// No description provided for @shellDirectMessages.
  ///
  /// In ja, this message translates to:
  /// **'▼ ダイレクトメッセージ'**
  String get shellDirectMessages;

  /// No description provided for @shellNoDms.
  ///
  /// In ja, this message translates to:
  /// **'まだ DM はありません'**
  String get shellNoDms;

  /// No description provided for @shellOtherRooms.
  ///
  /// In ja, this message translates to:
  /// **'▼ その他のルーム'**
  String get shellOtherRooms;

  /// No description provided for @shellMembersTab.
  ///
  /// In ja, this message translates to:
  /// **'メンバー'**
  String get shellMembersTab;

  /// No description provided for @shellThreadsTab.
  ///
  /// In ja, this message translates to:
  /// **'スレッド'**
  String get shellThreadsTab;

  /// No description provided for @shellThreadHint.
  ///
  /// In ja, this message translates to:
  /// **'メッセージの「スレッドを作成」または「n件の返信」を選ぶと、ここにスレッドが表示されます。'**
  String get shellThreadHint;

  /// メンバー一覧で自分の表示名に付ける印
  ///
  /// In ja, this message translates to:
  /// **'{name} (自分)'**
  String shellSelf(String name);

  /// メンバーが参加している通話名
  ///
  /// In ja, this message translates to:
  /// **'{call}に参加中'**
  String shellInCall(String call);

  /// メンバーが参加している通話名（ミュート中）
  ///
  /// In ja, this message translates to:
  /// **'{call}に参加中（消音）'**
  String shellInCallMuted(String call);

  /// メンバー一覧のオンライン見出し
  ///
  /// In ja, this message translates to:
  /// **'オンライン — {count}'**
  String shellOnlineSection(int count);

  /// メンバー一覧のオフライン見出し
  ///
  /// In ja, this message translates to:
  /// **'オフライン — {count}'**
  String shellOfflineSection(int count);

  /// オンラインがいないときのメンバー一覧見出し
  ///
  /// In ja, this message translates to:
  /// **'メンバー — {count}'**
  String shellMembersSection(int count);

  /// No description provided for @shellRoomInfo.
  ///
  /// In ja, this message translates to:
  /// **'ルーム情報'**
  String get shellRoomInfo;

  /// No description provided for @shellEncryption.
  ///
  /// In ja, this message translates to:
  /// **'暗号化'**
  String get shellEncryption;

  /// No description provided for @shellEncryptionMegolm.
  ///
  /// In ja, this message translates to:
  /// **'Megolm'**
  String get shellEncryptionMegolm;

  /// No description provided for @shellEncryptionNone.
  ///
  /// In ja, this message translates to:
  /// **'なし'**
  String get shellEncryptionNone;

  /// No description provided for @shellServer.
  ///
  /// In ja, this message translates to:
  /// **'サーバー'**
  String get shellServer;

  /// No description provided for @shellHomeTooltip.
  ///
  /// In ja, this message translates to:
  /// **'ホーム（ダイレクトメッセージ）'**
  String get shellHomeTooltip;

  /// No description provided for @shellAddSpace.
  ///
  /// In ja, this message translates to:
  /// **'スペースを作成・参加'**
  String get shellAddSpace;

  /// No description provided for @shellSettings.
  ///
  /// In ja, this message translates to:
  /// **'設定'**
  String get shellSettings;

  /// No description provided for @shellLogout.
  ///
  /// In ja, this message translates to:
  /// **'ログアウト'**
  String get shellLogout;

  /// No description provided for @shellVoiceConnected.
  ///
  /// In ja, this message translates to:
  /// **'音声接続済み'**
  String get shellVoiceConnected;

  /// No description provided for @shellVoiceConnecting.
  ///
  /// In ja, this message translates to:
  /// **'接続しています…'**
  String get shellVoiceConnecting;

  /// No description provided for @shellVoiceReconnecting.
  ///
  /// In ja, this message translates to:
  /// **'再接続しています…'**
  String get shellVoiceReconnecting;

  /// No description provided for @shellVoiceFailed.
  ///
  /// In ja, this message translates to:
  /// **'接続に失敗しました'**
  String get shellVoiceFailed;

  /// No description provided for @shellVoiceDisconnected.
  ///
  /// In ja, this message translates to:
  /// **'未接続'**
  String get shellVoiceDisconnected;

  /// No description provided for @shellVoiceDisconnect.
  ///
  /// In ja, this message translates to:
  /// **'切断'**
  String get shellVoiceDisconnect;

  /// No description provided for @shellVoiceMute.
  ///
  /// In ja, this message translates to:
  /// **'ミュート'**
  String get shellVoiceMute;

  /// No description provided for @shellVoiceUnmute.
  ///
  /// In ja, this message translates to:
  /// **'ミュート解除'**
  String get shellVoiceUnmute;

  /// No description provided for @shellVoiceDeafen.
  ///
  /// In ja, this message translates to:
  /// **'スピーカーミュート'**
  String get shellVoiceDeafen;

  /// No description provided for @shellVoiceUndeafen.
  ///
  /// In ja, this message translates to:
  /// **'スピーカーミュート解除'**
  String get shellVoiceUndeafen;

  /// No description provided for @shellVoiceSettings.
  ///
  /// In ja, this message translates to:
  /// **'音声設定'**
  String get shellVoiceSettings;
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
