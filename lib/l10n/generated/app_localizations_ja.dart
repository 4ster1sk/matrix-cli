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
  String get commonClose => '閉じる';

  @override
  String get commonDone => '完了';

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

  @override
  String get shellWelcomeTitle => 'チャンネルを選んでください';

  @override
  String get shellWelcomeBody => '左のサイドバーからチャンネルまたは DM を開きます';

  @override
  String get authTagline => 'Matrix のチャットと音声通話';

  @override
  String get authHomeserverLabel => 'ホームサーバー';

  @override
  String get authHomeserverHelp => 'matrix.org などの公開サーバー、または自分のサーバーのアドレス';

  @override
  String get authContinue => '続ける';

  @override
  String get authChange => '変更';

  @override
  String get authCheckingServer => 'サーバーを確認しています…';

  @override
  String get authCompleteBrowserLogin => 'ブラウザでログインを完了してください…';

  @override
  String get authLoggingIn => 'ログインしています…';

  @override
  String get authNoLoginMethod => 'このサーバーで使えるログイン方式がありません';

  @override
  String get authBrowserLogin => 'ブラウザでログイン';

  @override
  String get authOauthDescription => 'OAuth 2.0。パスワードはこのアプリに渡りません（推奨）';

  @override
  String get authSsoLogin => 'SSO でログイン';

  @override
  String authSsoProviderLogin(String provider) {
    return '$provider でログイン';
  }

  @override
  String get authPasswordLogin => 'パスワードでログイン';

  @override
  String get authUsernameHint => 'ユーザー名（@user:server も可）';

  @override
  String get authPasswordHint => 'パスワード';

  @override
  String get authLoginAction => 'ログイン';

  @override
  String get authErrorForbidden => 'ユーザー名またはパスワードが違います';

  @override
  String get authErrorUserDeactivated => 'このアカウントは無効化されています';

  @override
  String get authErrorLimitExceeded => '試行回数が多すぎます。しばらく待ってからやり直してください';

  @override
  String get authHomeserverRequired => 'ホームサーバーを入力してください';

  @override
  String get authHomeserverInvalidUrl => 'URL として解釈できません';

  @override
  String get authPageSuccessTitle => 'ログインしました';

  @override
  String authPageSuccessBody(String appName) {
    return '$appName に戻ってください。このタブは閉じてかまいません。';
  }

  @override
  String get authPageFailureTitle => 'ログインできませんでした';

  @override
  String get authBrowserNoResponse => 'ブラウザからの応答がありません';

  @override
  String authBrowserOpenFailed(String uri) {
    return 'ブラウザを開けません: $uri';
  }

  @override
  String get authMissingAuthCode => '認可コードを受け取れませんでした';

  @override
  String get authMissingLoginToken => 'ログイントークンを受け取れませんでした';

  @override
  String spacesCreateChannelTitle(String space) {
    return '「$space」にチャンネルを作成';
  }

  @override
  String get spacesChannelKindText => 'テキスト';

  @override
  String get spacesChannelKindVoice => 'ボイス';

  @override
  String get spacesChannelNameHint => 'チャンネル名';

  @override
  String get spacesChannelEncrypted => 'エンドツーエンド暗号化';

  @override
  String get spacesChannelEncryptionIrreversible => 'あとから無効にはできません';

  @override
  String get spacesCreate => '作成';

  @override
  String spacesCreateChannelFailed(String error) {
    return 'チャンネルを作成できませんでした: $error';
  }

  @override
  String get spacesTitle => 'スペース';

  @override
  String get spacesTabCreate => '作成する';

  @override
  String get spacesTabJoin => '参加する';

  @override
  String get spacesNameHint => 'スペースの名前（例: 開発チーム）';

  @override
  String get spacesJoinHint => '#space:matrix.org または https://matrix.to/#/…';

  @override
  String get spacesJoin => '参加';

  @override
  String spacesActionFailed(String error) {
    return 'できませんでした: $error';
  }

  @override
  String get spacesDmTitle => 'ダイレクトメッセージ';

  @override
  String get spacesDmStart => '開始';

  @override
  String get spacesDmInvalidUserId => 'ユーザー ID は @user:server の形式で入力してください';

  @override
  String spacesDmStartFailed(String error) {
    return 'DM を開始できませんでした: $error';
  }

  @override
  String get spacesDefaultTextCategory => 'テキストチャンネル';

  @override
  String get spacesDefaultVoiceCategory => 'ボイスチャンネル';

  @override
  String get shellSpaceNotFound => 'スペースが見つかりません';

  @override
  String get shellSpaceMenu => 'スペースのメニュー';

  @override
  String get shellInviteLink => '招待リンク';

  @override
  String get shellClose => '閉じる';

  @override
  String get shellLeaveSpaceFailed => 'スペースから退出できませんでした';

  @override
  String get shellCreateTextChannel => 'テキストチャンネルを作成';

  @override
  String get shellCreateVoiceChannel => 'ボイスチャンネルを作成';

  @override
  String get shellLeaveSpace => 'スペースから退出';

  @override
  String get shellJoinChannelFailed => 'チャンネルに参加できませんでした';

  @override
  String get shellJoin => '参加';

  @override
  String shellParticipantCount(int count) {
    return '$count人';
  }

  @override
  String get shellSpeaking => '発話中';

  @override
  String get shellHome => 'ホーム';

  @override
  String shellInviteSection(int count) {
    return '招待 — $count';
  }

  @override
  String get shellDirectMessages => '▼ ダイレクトメッセージ';

  @override
  String get shellNoDms => 'まだ DM はありません';

  @override
  String get shellOtherRooms => '▼ その他のルーム';

  @override
  String get shellMembersTab => 'メンバー';

  @override
  String get shellThreadsTab => 'スレッド';

  @override
  String get shellThreadHint => 'メッセージの「スレッドを作成」または「n件の返信」を選ぶと、ここにスレッドが表示されます。';

  @override
  String shellSelf(String name) {
    return '$name (自分)';
  }

  @override
  String shellInCall(String call) {
    return '$callに参加中';
  }

  @override
  String shellInCallMuted(String call) {
    return '$callに参加中（消音）';
  }

  @override
  String shellOnlineSection(int count) {
    return 'オンライン — $count';
  }

  @override
  String shellOfflineSection(int count) {
    return 'オフライン — $count';
  }

  @override
  String shellMembersSection(int count) {
    return 'メンバー — $count';
  }

  @override
  String get shellRoomInfo => 'ルーム情報';

  @override
  String get shellEncryption => '暗号化';

  @override
  String get shellEncryptionMegolm => 'Megolm';

  @override
  String get shellEncryptionNone => 'なし';

  @override
  String get shellServer => 'サーバー';

  @override
  String get shellHomeTooltip => 'ホーム（ダイレクトメッセージ）';

  @override
  String get shellAddSpace => 'スペースを作成・参加';

  @override
  String get shellSettings => '設定';

  @override
  String get shellLogout => 'ログアウト';

  @override
  String get shellVoiceConnected => '音声接続済み';

  @override
  String get shellVoiceConnecting => '接続しています…';

  @override
  String get shellVoiceReconnecting => '再接続しています…';

  @override
  String get shellVoiceFailed => '接続に失敗しました';

  @override
  String get shellVoiceDisconnected => '未接続';

  @override
  String get shellVoiceDisconnect => '切断';

  @override
  String get shellVoiceMute => 'ミュート';

  @override
  String get shellVoiceUnmute => 'ミュート解除';

  @override
  String get shellVoiceDeafen => 'スピーカーミュート';

  @override
  String get shellVoiceUndeafen => 'スピーカーミュート解除';

  @override
  String get shellVoiceSettings => '音声設定';

  @override
  String get chatTimeJustNow => 'たった今';

  @override
  String chatTimeMinutesAgo(int minutes) {
    return '$minutes分前';
  }

  @override
  String chatTimeYesterday(String time) {
    return '昨日 $time';
  }

  @override
  String chatTimeThisYear(int month, int day, String time) {
    return '$month/$day $time';
  }

  @override
  String chatTimeOtherYear(int year, int month, int day, String time) {
    return '$year/$month/$day $time';
  }

  @override
  String chatDateSeparator(int year, int month, int day) {
    return '$year年$month月$day日';
  }

  @override
  String get chatEditedSuffix => '・ 編集済';

  @override
  String get chatEditedMarker => '（編集済）';

  @override
  String chatThreadReplyCount(int count) {
    return '$count件の返信';
  }

  @override
  String chatThreadLastUpdated(String time) {
    return '最終更新 $time';
  }

  @override
  String get chatMessageRedacted => 'メッセージは削除されました';

  @override
  String get chatMessageUndecryptable => 'このメッセージを復号できません（鍵を待っています）';

  @override
  String get chatSendFailed => '送信できませんでした';

  @override
  String get chatResendFailed => '再送できませんでした';

  @override
  String get chatResend => '再送';

  @override
  String get chatDiscardFailed => '破棄できませんでした';

  @override
  String get chatDiscard => '破棄';

  @override
  String chatSystemRoomCreated(String who) {
    return '$who がルームを作成しました';
  }

  @override
  String chatSystemRoomNameChanged(String who, String name) {
    return '$who がルーム名を「$name」に変更しました';
  }

  @override
  String chatSystemRoomTopicChanged(String who) {
    return '$who がトピックを変更しました';
  }

  @override
  String chatSystemEncryptionEnabled(String who) {
    return '$who がエンドツーエンド暗号化を有効にしました';
  }

  @override
  String chatSystemJoined(String target) {
    return '$target が参加しました';
  }

  @override
  String chatSystemDeclinedInvite(String target) {
    return '$target が招待を辞退しました';
  }

  @override
  String chatSystemKicked(String who, String target) {
    return '$who が $target を退出させました';
  }

  @override
  String chatSystemLeft(String target) {
    return '$target が退出しました';
  }

  @override
  String chatSystemInvited(String who, String target) {
    return '$who が $target を招待しました';
  }

  @override
  String chatSystemBanned(String who, String target) {
    return '$who が $target をBANしました';
  }

  @override
  String chatSystemMembershipChanged(String target) {
    return '$target のメンバー状態が変わりました';
  }

  @override
  String get chatRoomNotFound => 'ルームが見つかりません';

  @override
  String get chatCallChat => '通話チャット';

  @override
  String get chatOpenFullscreen => 'チャットを全画面で開く';

  @override
  String get chatCloseSidePane => 'チャットサイドペインを閉じる';

  @override
  String get chatCallView => '通話画面';

  @override
  String get chatThreads => 'スレッド';

  @override
  String get chatMembers => 'メンバー';

  @override
  String chatTimelineLoadFailed(String error) {
    return '読み込めません: $error';
  }

  @override
  String get chatLoadOlderMessages => '過去のメッセージを読み込む';

  @override
  String chatRoomWelcome(String room) {
    return '#$room へようこそ';
  }

  @override
  String get chatRoomStartBody => 'ここがこのチャンネルの始まりです。';

  @override
  String get chatInviteBody => 'このルームに招待されています。';

  @override
  String get chatDeclineInviteFailed => '招待を辞退できませんでした';

  @override
  String get chatDeclineInvite => '辞退';

  @override
  String get chatJoinRoomFailed => 'ルームに参加できませんでした';

  @override
  String get chatJoin => '参加';

  @override
  String get chatDownload => 'ダウンロード';

  @override
  String get chatChooseSaveLocation => '保存先を選択';

  @override
  String chatSavedFile(String name) {
    return '保存しました: $name';
  }

  @override
  String chatSaveFileFailed(String error) {
    return '保存できませんでした: $error';
  }

  @override
  String get chatEncrypted => '暗号化';

  @override
  String get chatChooseAttachFile => '添付するファイルを選択';

  @override
  String chatFileReadFailed(String name, String error) {
    return 'ファイルを読み込めませんでした ($name): $error';
  }

  @override
  String chatFilePickFailed(String error) {
    return 'ファイルを選択できませんでした: $error';
  }

  @override
  String chatSendFailedWithError(String error) {
    return '送信できませんでした: $error';
  }

  @override
  String chatComposerHint(String room) {
    return '#$room へメッセージを入力… (Markdown / 添付対応)';
  }

  @override
  String get chatCannotPostNoEncryption => '暗号化が利用できないため、このチャンネルには投稿できません';

  @override
  String get chatCannotPost => 'このチャンネルには投稿できません';

  @override
  String get chatAttachFile => 'ファイルを添付';

  @override
  String get chatEmoji => '絵文字';

  @override
  String get chatSend => '送信';

  @override
  String chatSendWithShortcut(String shortcut) {
    return '送信 ($shortcut)';
  }

  @override
  String chatSaveWithShortcut(String shortcut) {
    return '保存 ($shortcut)';
  }

  @override
  String get chatEditingMessage => 'メッセージを編集中（Esc でキャンセル）';

  @override
  String chatReplyingTo(String who) {
    return '$who に返信中';
  }

  @override
  String get chatReactionFailed => 'リアクションを送れませんでした';

  @override
  String get chatDeleteMessageFailed => 'メッセージを削除できませんでした';

  @override
  String get chatDeleteConfirmTitle => 'メッセージを削除しますか？';

  @override
  String get chatDeleteConfirmBody => '削除したメッセージは元に戻せません。';

  @override
  String get chatDelete => '削除';

  @override
  String get chatReaction => 'リアクション';

  @override
  String get chatReply => '返信';

  @override
  String get chatCreateThread => 'スレッドを作成';

  @override
  String get chatEdit => '編集';

  @override
  String get chatChooseReaction => 'リアクションを選ぶ';

  @override
  String get chatCopyText => 'テキストをコピー';

  @override
  String get chatThreadReplyHint => 'スレッドに返信…';
}
