// ボイス通話チャットサイドペインの状態遷移・幅クランプの単体テスト。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/theme.dart';

void main() {
  group('clampVoiceChatPaneWidth', () {
    test('最小 280〜最大 520 にクランプされ NaN は既定値にフォールバックする', () {
      expect(clampVoiceChatPaneWidth(100), MvSize.voiceChatPaneMin);
      expect(clampVoiceChatPaneWidth(900), MvSize.voiceChatPaneMax);
      expect(clampVoiceChatPaneWidth(420), 420.0);
      expect(clampVoiceChatPaneWidth(double.nan), MvSize.voiceChatPane);
    });

    test('利用可能幅が狭い場合は maxAvailable で上限が制限され最小幅を下回らない', () {
      expect(clampVoiceChatPaneWidth(450, maxAvailable: 340), 340.0);
      expect(
        clampVoiceChatPaneWidth(450, maxAvailable: 200),
        MvSize.voiceChatPaneMin,
      );
      expect(clampVoiceChatPaneWidth(double.nan, maxAvailable: 310), 310.0);
    });
  });

  group('NavController voiceChatPane', () {
    test('初期状態は閉じており、トグルと幅変更が正しく反映される', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(navProvider).showVoiceChatPane, isFalse);
      expect(
        container.read(navProvider).voiceChatPaneWidth,
        MvSize.voiceChatPane,
      );

      final notifier = container.read(navProvider.notifier);
      notifier.toggleVoiceChatPane();
      expect(container.read(navProvider).showVoiceChatPane, isTrue);

      notifier.setVoiceChatPaneWidth(440);
      expect(container.read(navProvider).voiceChatPaneWidth, 440.0);

      notifier.setVoiceChatPaneWidth(999);
      expect(
        container.read(navProvider).voiceChatPaneWidth,
        MvSize.voiceChatPaneMax,
      );

      notifier.toggleVoiceChatPane();
      expect(container.read(navProvider).showVoiceChatPane, isFalse);
    });

    test('MainView.voice でスレッドを開くとサイドペインが開き、閉じるとスレッドがクリアされる', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom('!voice:example.org', view: MainView.voice);
      expect(container.read(navProvider).showVoiceChatPane, isFalse);

      notifier.openThread(r'$root1');
      final opened = container.read(navProvider);
      expect(opened.showVoiceChatPane, isTrue);
      expect(opened.threadRootId, r'$root1');

      notifier.closeThread();
      final afterCloseThread = container.read(navProvider);
      expect(afterCloseThread.showVoiceChatPane, isTrue);
      expect(afterCloseThread.threadRootId, isNull);

      notifier.openThread(r'$root2');
      notifier.setVoiceChatPane(false);
      final afterClosePane = container.read(navProvider);
      expect(afterClosePane.showVoiceChatPane, isFalse);
      expect(afterClosePane.threadRootId, isNull);
      expect(afterClosePane.rightPanel, RightPanel.members);
    });

    test('全画面チャットでスレッドを開いたあと閉じた状態のボイス画面へ戻るとスレッドがクリアされる', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom('!voice:example.org', view: MainView.chat);
      notifier.openThread(r'$root1');
      expect(container.read(navProvider).threadRootId, r'$root1');
      expect(container.read(navProvider).rightPanel, RightPanel.thread);

      notifier.setMainView(MainView.voice);
      final backToVoice = container.read(navProvider);
      expect(backToVoice.showVoiceChatPane, isFalse);
      expect(backToVoice.threadRootId, isNull);
      expect(backToVoice.rightPanel, RightPanel.members);
    });

    test('ボイス画面でペインを開くとメンバー一覧が隠れ、ペインを閉じると戻る', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom('!voice:example.org', view: MainView.voice);
      expect(container.read(navProvider).isMembersPanelVisible, isTrue);

      notifier.toggleVoiceChatPane();
      final paneOpen = container.read(navProvider);
      expect(paneOpen.isVoiceChatPaneVisible, isTrue);
      expect(paneOpen.isMembersPanelVisible, isFalse);
      // 右カラムの開閉設定自体はチャットと共有したまま変更しない。
      expect(paneOpen.showRightPanel, isTrue);

      notifier.setVoiceChatPane(false);
      final paneClosed = container.read(navProvider);
      expect(paneClosed.isVoiceChatPaneVisible, isFalse);
      expect(paneClosed.isMembersPanelVisible, isTrue);
    });

    test('ボイス画面でペインを開いたあとメンバー一覧を開くとペインが閉じる', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom('!voice:example.org', view: MainView.voice);
      notifier.toggleVoiceChatPane();
      expect(container.read(navProvider).isVoiceChatPaneVisible, isTrue);

      notifier.setRightPanel(RightPanel.members);
      final membersOpen = container.read(navProvider);
      expect(membersOpen.isVoiceChatPaneVisible, isFalse);
      expect(membersOpen.isMembersPanelVisible, isTrue);
    });

    test('ボイス画面でスレッドを開くとペインに表示されメンバー一覧は隠れる', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom('!voice:example.org', view: MainView.voice);
      expect(container.read(navProvider).isMembersPanelVisible, isTrue);

      notifier.openThread(r'$root1');
      final opened = container.read(navProvider);
      expect(opened.isVoiceChatPaneVisible, isTrue);
      expect(opened.isMembersPanelVisible, isFalse);
      expect(opened.rightPanel, RightPanel.thread);
      expect(opened.threadRootId, r'$root1');
    });

    test('テキストチャットへ移るとペインが閉じ、メンバー一覧の開閉設定を引き継ぐ', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom('!voice:example.org', view: MainView.voice);
      notifier.toggleVoiceChatPane();
      expect(container.read(navProvider).isVoiceChatPaneVisible, isTrue);

      notifier.setMainView(MainView.chat);
      final chat = container.read(navProvider);
      expect(chat.isVoiceChatPaneVisible, isFalse);
      expect(chat.isMembersPanelVisible, isTrue);

      // チャットでメンバー一覧を閉じた状態がボイス画面にも引き継がれる。
      notifier.toggleRightPanel();
      expect(container.read(navProvider).isMembersPanelVisible, isFalse);
      notifier.setMainView(MainView.voice);
      expect(container.read(navProvider).isVoiceChatPaneVisible, isFalse);
      expect(container.read(navProvider).isMembersPanelVisible, isFalse);

      // 開いたまま戻れば開いている。
      notifier.setMainView(MainView.chat);
      notifier.toggleRightPanel();
      expect(container.read(navProvider).isMembersPanelVisible, isTrue);
      notifier.setMainView(MainView.voice);
      expect(container.read(navProvider).isMembersPanelVisible, isTrue);
    });

    test('テキストチャットのスペースへ移るとペイン状態が残留しない', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom(
        '!voice:example.org',
        view: MainView.voice,
        spaceId: '!s1:x',
      );
      notifier.toggleVoiceChatPane();
      expect(container.read(navProvider).showVoiceChatPane, isTrue);

      // ボイス画面ではないスペース（メインビューはテキストチャット）へ移る。
      notifier.selectSpace('!s2:x');
      final chatSpace = container.read(navProvider);
      expect(chatSpace.mainView, MainView.chat);
      expect(chatSpace.showVoiceChatPane, isFalse);
      expect(chatSpace.isMembersPanelVisible, isTrue);

      // ボイス画面のスペースへ戻ってもペインは閉じたままで、メンバー一覧は
      // 開閉設定どおりに表示される。
      notifier.selectSpace('!s1:x');
      final voiceSpace = container.read(navProvider);
      expect(voiceSpace.mainView, MainView.voice);
      expect(voiceSpace.showVoiceChatPane, isFalse);
      expect(voiceSpace.isMembersPanelVisible, isTrue);
    });

    test('チャット画面ではペインの開閉がメンバー一覧の表示に影響しない', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(navProvider.notifier);
      notifier.openRoom('!chat:example.org', view: MainView.chat);
      expect(container.read(navProvider).isMembersPanelVisible, isTrue);

      notifier.toggleVoiceChatPane();
      final paneOpen = container.read(navProvider);
      expect(paneOpen.isMembersPanelVisible, isTrue);

      notifier.toggleVoiceChatPane();
      expect(container.read(navProvider).isMembersPanelVisible, isTrue);
    });
  });
}
