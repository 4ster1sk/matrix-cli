// 右カラムとルーム情報の表示に関する回帰テスト。

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sardry/app/navigation.dart';
import 'package:sardry/app/theme.dart';
import 'package:sardry/app/widgets/mv_avatar.dart';
import 'package:sardry/features/shell/member_list.dart';
import 'package:sardry/features/shell/user_info_dialog.dart';
import 'package:sardry/features/voice/voice_models.dart';
import 'package:sardry/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'member_list_test_support.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));

  setUpAll(() {
    registerFallbackValue(const UserId('@fallback:example.org'));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('memberRoleGroupOf', () {
    test('オーナーおよび PL 100 以上を admin に分類する', () {
      expect(memberRoleGroupOf(PowerLevel.owner), MemberRoleGroup.admin);
      expect(memberRoleGroupOf(PowerLevel(150)), MemberRoleGroup.admin);
      expect(memberRoleGroupOf(PowerLevel(100)), MemberRoleGroup.admin);
    });

    test('PL 50 以上 100 未満を moderator に分類する', () {
      expect(memberRoleGroupOf(PowerLevel(99)), MemberRoleGroup.moderator);
      expect(memberRoleGroupOf(PowerLevel(50)), MemberRoleGroup.moderator);
    });

    test('PL 50 未満を member に分類する', () {
      expect(memberRoleGroupOf(PowerLevel(49)), MemberRoleGroup.member);
      expect(memberRoleGroupOf(PowerLevel(0)), MemberRoleGroup.member);
      expect(memberRoleGroupOf(PowerLevel(-10)), MemberRoleGroup.member);
    });
  });

  group('memberRoleLabel', () {
    test('ロール区分に対応するローカライズ済みラベルを返す', () {
      expect(
        memberRoleLabel(l10n, MemberRoleGroup.admin),
        l10n.shellUserInfoRoleAdmin,
      );
      expect(
        memberRoleLabel(l10n, MemberRoleGroup.moderator),
        l10n.shellUserInfoRoleModerator,
      );
      expect(
        memberRoleLabel(l10n, MemberRoleGroup.member),
        l10n.shellUserInfoRoleMember,
      );
    });
  });

  group('UserInfoDialog', () {
    testWidgets('メンバー行をタップすると基本情報とロールを表示し、閉じるボタンで閉じる', (tester) async {
      final users = <User>[mockUser('@bob:example.org', 'Bob')];
      final room = mockRoom(
        powerLevels: {'@bob:example.org': PowerLevel.admin},
      );

      await pumpMemberList(tester, room: room, users: users);

      expect(find.byType(UserInfoDialog), findsNothing);

      final row = find.ancestor(
        of: find.text('Bob'),
        matching: find.byType(InkWell),
      );
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));

      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsOneWidget);
      final dialog = find.byType(UserInfoDialog);
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(l10n.shellUserInfoTitle),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Bob')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('@bob:example.org')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(l10n.shellUserInfoRole),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(l10n.shellUserInfoRoleAdmin),
        ),
        findsOneWidget,
      );

      final avatar = tester.widget<MvAvatar>(
        find.descendant(of: dialog, matching: find.byType(MvAvatar)),
      );
      expect(avatar.size, 64);

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsNothing);
    });

    testWidgets('自分の行をタップすると表示名に自分表記が付く', (tester) async {
      final users = <User>[
        mockUser('@me:example.org', 'Alice'),
        mockUser('@mod:example.org', 'ModUser'),
      ];
      final room = mockRoom(
        powerLevels: {
          '@me:example.org': PowerLevel.user,
          '@mod:example.org': PowerLevel.moderator,
        },
      );

      await pumpMemberList(
        tester,
        room: room,
        users: users,
        selfUserId: '@me:example.org',
      );

      await tester.tap(find.text(l10n.shellSelf('Alice')));
      await tester.pumpAndSettle();

      final dialog = find.byType(UserInfoDialog);
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(l10n.shellSelf('Alice')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(l10n.shellUserInfoRoleMember),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('@me:example.org')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('ModUser'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(UserInfoDialog),
          matching: find.text(l10n.shellUserInfoRoleModerator),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(UserInfoDialog),
          matching: find.text(l10n.commonClose),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsNothing);
    });

    testWidgets('ユーザー ID をコピーすると完了表示を経て元に戻る', (tester) async {
      final clipboardCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              clipboardCalls.add(call);
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final users = <User>[mockUser('@bob:example.org', 'Bob')];
      await pumpMemberList(tester, room: mockRoom(), users: users);

      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();

      final dialog = find.byType(UserInfoDialog);
      final copyButton = find.descendant(
        of: dialog,
        matching: find.byTooltip(l10n.shellUserInfoCopyUserId),
      );
      expect(copyButton, findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.copy)),
        findsOneWidget,
      );

      await tester.tap(copyButton);
      await tester.pump();

      expect(clipboardCalls, hasLength(1));
      expect(clipboardCalls.single.method, 'Clipboard.setData');
      expect(clipboardCalls.single.arguments, {'text': '@bob:example.org'});
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.copy)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.byTooltip(l10n.shellUserInfoUserIdCopied),
        ),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 2));

      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.copy)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.check)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.byTooltip(l10n.shellUserInfoCopyUserId),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsNothing);
    });

    testWidgets('長い表示名とユーザー ID を省略せずに折り返して表示する', (tester) async {
      final longName = 'VeryLongDisplayNameWithoutAnySpaces${'x' * 40}';
      final longId = '@${'a' * 80}:example.org';
      final users = <User>[mockUser(longId, longName)];
      await pumpMemberList(tester, room: mockRoom(), users: users);

      await tester.tap(find.text(longName));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final dialog = find.byType(UserInfoDialog);
      final nameText = find.descendant(
        of: dialog,
        matching: find.text(longName),
      );
      final idText = find.descendant(of: dialog, matching: find.text(longId));
      expect(nameText, findsOneWidget);
      expect(idText, findsOneWidget);

      final nameWidget = tester.widget<Text>(nameText);
      expect(nameWidget.maxLines, isNull);
      expect(nameWidget.overflow, isNull);
      final idWidget = tester.widget<Text>(idText);
      expect(idWidget.maxLines, isNull);
      expect(idWidget.overflow, isNull);

      int lineCount(RenderParagraph paragraph, int length) => paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: length),
          )
          .map((box) => box.top.round())
          .toSet()
          .length;
      final nameParagraph = tester.renderObject<RenderParagraph>(nameText);
      final idParagraph = tester.renderObject<RenderParagraph>(idText);
      expect(lineCount(nameParagraph, longName.length), greaterThan(1));
      expect(lineCount(idParagraph, longId.length), greaterThan(1));

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsNothing);
    });

    testWidgets('コピー直後にダイアログを閉じても保留タイマーで例外にならない', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final users = <User>[mockUser('@bob:example.org', 'Bob')];
      await pumpMemberList(tester, room: mockRoom(), users: users);

      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();

      final dialog = find.byType(UserInfoDialog);
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.byKey(const ValueKey('user-info-copy-id')),
        ),
      );
      await tester.pump();
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(UserInfoDialog), findsNothing);

      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('コピーを再タップすると完了表示の時間が延長される', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final users = <User>[mockUser('@bob:example.org', 'Bob')];
      await pumpMemberList(tester, room: mockRoom(), users: users);

      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();

      final dialog = find.byType(UserInfoDialog);
      final copyButton = find.descendant(
        of: dialog,
        matching: find.byKey(const ValueKey('user-info-copy-id')),
      );
      await tester.tap(copyButton);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );

      await tester.tap(copyButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );

      await tester.pump(const Duration(milliseconds: 600));
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.copy)),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsNothing);
    });

    testWidgets('クリップボードへのコピーに失敗してもクラッシュしない', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              throw PlatformException(code: 'clipboard-unavailable');
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final users = <User>[mockUser('@bob:example.org', 'Bob')];
      await pumpMemberList(tester, room: mockRoom(), users: users);

      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();

      final dialog = find.byType(UserInfoDialog);
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.byTooltip(l10n.shellUserInfoCopyUserId),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.copy)),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsNothing);
    });

    testWidgets('ルームが見つからない場合はロールをメンバーとして表示する', (tester) async {
      final users = <User>[mockUser('@bob:example.org', 'Bob')];

      await pumpMemberList(tester, room: null, users: users);

      await tester.tap(find.text('Bob'));
      await tester.pumpAndSettle();

      final dialog = find.byType(UserInfoDialog);
      expect(
        find.descendant(
          of: dialog,
          matching: find.text(l10n.shellUserInfoRoleMember),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: dialog, matching: find.text(l10n.commonClose)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(UserInfoDialog), findsNothing);
    });
  });

  group('MemberList', () {
    testWidgets('ロールごとのセクションに分けて権限降順・表示名昇順で表示する', (tester) async {
      final users = <User>[
        mockUser('@member_b:example.org', 'Beta'),
        mockUser('@member_a:example.org', 'alpha'),
        mockUser('@mod_low:example.org', 'ModLow'),
        mockUser('@mod_high:example.org', 'ModHigh'),
        mockUser('@admin:example.org', 'AdminUser'),
        mockUser('@owner:example.org', 'OwnerUser'),
      ];
      final room = mockRoom(
        powerLevels: {
          '@owner:example.org': PowerLevel.owner,
          '@admin:example.org': PowerLevel.admin,
          '@mod_high:example.org': PowerLevel(80),
          '@mod_low:example.org': PowerLevel.moderator,
          '@member_a:example.org': PowerLevel.user,
          '@member_b:example.org': PowerLevel.user,
        },
      );

      await pumpMemberList(tester, room: room, users: users);

      expect(find.text(l10n.shellAdminsSection(2)), findsOneWidget);
      expect(find.text(l10n.shellModeratorsSection(2)), findsOneWidget);
      expect(find.text(l10n.shellMembersSection(2)), findsOneWidget);

      final orderedTexts = [
        l10n.shellAdminsSection(2),
        'OwnerUser',
        'AdminUser',
        l10n.shellModeratorsSection(2),
        'ModHigh',
        'ModLow',
        l10n.shellMembersSection(2),
        'alpha',
        'Beta',
      ];
      final ys = [
        for (final label in orderedTexts)
          tester.getTopLeft(find.text(label)).dy,
      ];
      for (var i = 1; i < ys.length; i++) {
        expect(
          ys[i],
          greaterThan(ys[i - 1]),
          reason: '${orderedTexts[i]} は ${orderedTexts[i - 1]} より下にあること',
        );
      }
    });

    testWidgets('該当者が 0 人のロールセクションは表示しない', (tester) async {
      final users = <User>[
        mockUser('@admin:example.org', 'AdminUser'),
        mockUser('@member:example.org', 'MemberUser'),
      ];
      final room = mockRoom(
        powerLevels: {
          '@admin:example.org': PowerLevel.admin,
          '@member:example.org': PowerLevel.user,
        },
      );

      await pumpMemberList(tester, room: room, users: users);

      expect(find.text(l10n.shellAdminsSection(1)), findsOneWidget);
      expect(find.text(l10n.shellModeratorsSection(0)), findsNothing);
      expect(find.text(l10n.shellMembersSection(1)), findsOneWidget);
    });

    testWidgets('オンラインドットやグレーアウトを付けず、自分表記と通話参加中表示を維持する', (tester) async {
      const spaceId = '!space:example.org';
      final voiceRoom = mockRoom(id: kVoiceRoomId, displayName: '雑談ボイス');
      final space = mockRoom(
        id: spaceId,
        isSpace: true,
        spaceChildren: [spaceChild(kRoomId), spaceChild(kVoiceRoomId)],
      );

      final users = <User>[
        mockUser('@me:example.org', 'Alice'),
        mockUser('@bob:example.org', 'Bob'),
      ];
      final room = mockRoom(
        powerLevels: {
          '@me:example.org': PowerLevel.admin,
          '@bob:example.org': PowerLevel.user,
        },
      );

      await pumpMemberList(
        tester,
        room: room,
        users: users,
        selfUserId: '@me:example.org',
        spaceId: spaceId,
        rooms: [space, voiceRoom],
        voiceParticipants: {
          kVoiceRoomId: const [
            VoiceParticipant(
              userId: '@me:example.org',
              deviceId: 'DEV_ALICE',
              displayName: 'Alice',
              isLocal: true,
            ),
            VoiceParticipant(
              userId: '@bob:example.org',
              deviceId: 'DEV_BOB',
              displayName: 'Bob',
              isMuted: true,
            ),
          ],
        },
      );

      expect(find.text(l10n.shellSelf('Alice')), findsOneWidget);
      expect(find.text('Bob'), findsOneWidget);
      expect(find.text(l10n.shellInCall('雑談ボイス')), findsOneWidget);
      expect(find.text(l10n.shellInCallMuted('雑談ボイス')), findsOneWidget);

      final avatars = tester.widgetList<MvAvatar>(find.byType(MvAvatar));
      expect(avatars.length, 2);
      for (final avatar in avatars) {
        expect(avatar.presence, PresenceDot.none);
        expect(avatar.dim, isFalse);
      }
    });

    testWidgets('ルームが見つからない場合でもクラッシュせず全員をメンバーとして表示する', (tester) async {
      final users = <User>[
        mockUser('@member_b:example.org', 'Beta'),
        mockUser('@member_a:example.org', 'alpha'),
      ];

      await pumpMemberList(tester, room: null, users: users);

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.shellAdminsSection(2)), findsNothing);
      expect(find.text(l10n.shellModeratorsSection(2)), findsNothing);
      expect(find.text(l10n.shellMembersSection(2)), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('alpha')).dy,
        lessThan(tester.getTopLeft(find.text('Beta')).dy),
      );
    });

    testWidgets('メンバーが 0 人のときはセクション見出しを表示しない', (tester) async {
      await pumpMemberList(tester, room: mockRoom(), users: const <User>[]);

      expect(tester.takeException(), isNull);
      expect(find.text(l10n.shellAdminsSection(0)), findsNothing);
      expect(find.text(l10n.shellModeratorsSection(0)), findsNothing);
      expect(find.text(l10n.shellMembersSection(0)), findsNothing);
    });

    testWidgets('同一権限・同一表示名はユーザー ID 昇順で並べる', (tester) async {
      final users = <User>[
        mockUser('@b:example.org', 'SameName'),
        mockUser('@a:example.org', 'SameName'),
      ];

      await pumpMemberList(tester, room: mockRoom(), users: users);

      final seeds = tester
          .widgetList<MvAvatar>(find.byType(MvAvatar))
          .map((avatar) => avatar.seed)
          .toList();
      expect(seeds, ['@a:example.org', '@b:example.org']);
    });

    testWidgets('大文字小文字だけが異なる同名もユーザー ID 昇順で並べる', (tester) async {
      final users = <User>[
        mockUser('@b:example.org', 'alice'),
        mockUser('@a:example.org', 'ALICE'),
      ];

      await pumpMemberList(tester, room: mockRoom(), users: users);

      final seeds = tester
          .widgetList<MvAvatar>(find.byType(MvAvatar))
          .map((avatar) => avatar.seed)
          .toList();
      expect(seeds, ['@a:example.org', '@b:example.org']);
    });

    for (final (label, palette) in [
      ('ダークテーマ', AppBuiltinThemes.green.dark),
      ('ライトテーマ', AppBuiltinThemes.green.light),
    ]) {
      testWidgets('$labelで見出しとユーザー名にテーマの文字色トークンを使う', (tester) async {
        final users = <User>[
          mockUser('@admin:example.org', 'AdminUser'),
          mockUser('@member:example.org', 'Alice'),
        ];
        final room = mockRoom(
          powerLevels: {
            '@admin:example.org': PowerLevel.admin,
            '@member:example.org': PowerLevel.user,
          },
        );

        await pumpMemberList(
          tester,
          room: room,
          users: users,
          palette: palette,
        );

        final context = tester.element(find.byType(MemberList));
        expect(context.appColors.textStrong, palette.textStrong);
        expect(context.appColors.textDim, palette.textDim);

        final header = tester.widget<Text>(
          find.text(l10n.shellAdminsSection(1)),
        );
        expect(header.style?.color, context.appText.category.color);

        final userName = tester.widget<Text>(find.text('Alice'));
        expect(userName.style?.color, context.appText.user.color);
      });
    }

    testWidgets('同じスペース直下と子スペース配下の VC 参加中を表示する', (tester) async {
      const spaceId = '!space:example.org';
      const categoryId = '!category:example.org';
      const directVoiceId = '!direct-voice:example.org';
      const childVoiceId = '!child-voice:example.org';

      final space = mockRoom(
        id: spaceId,
        isSpace: true,
        spaceChildren: [
          spaceChild(kRoomId),
          spaceChild(categoryId),
          spaceChild(directVoiceId),
        ],
      );
      final category = mockRoom(
        id: categoryId,
        isSpace: true,
        spaceChildren: [spaceChild(childVoiceId)],
      );
      final directVoice = mockRoom(id: directVoiceId, displayName: '直下ボイス');
      final childVoice = mockRoom(id: childVoiceId, displayName: '子スペースボイス');
      final users = <User>[
        mockUser('@bob:example.org', 'Bob'),
        mockUser('@carol:example.org', 'Carol'),
      ];
      final room = mockRoom();

      await pumpMemberList(
        tester,
        room: room,
        users: users,
        spaceId: spaceId,
        rooms: [space, category, directVoice, childVoice],
        voiceParticipants: {
          directVoiceId: const [
            VoiceParticipant(
              userId: '@bob:example.org',
              deviceId: 'DEV_BOB',
              displayName: 'Bob',
            ),
          ],
          childVoiceId: const [
            VoiceParticipant(
              userId: '@carol:example.org',
              deviceId: 'DEV_CAROL',
              displayName: 'Carol',
              isMuted: true,
            ),
          ],
        },
      );

      expect(find.text(l10n.shellInCall('直下ボイス')), findsOneWidget);
      expect(find.text(l10n.shellInCallMuted('子スペースボイス')), findsOneWidget);
    });

    testWidgets('別スペースの VC に参加しているメンバーには参加中を表示しない', (tester) async {
      const spaceId = '!space-a:example.org';
      const otherSpaceId = '!space-b:example.org';
      const otherVoiceId = '!other-voice:example.org';

      final space = mockRoom(
        id: spaceId,
        isSpace: true,
        spaceChildren: [spaceChild(kRoomId)],
      );
      final otherSpace = mockRoom(
        id: otherSpaceId,
        isSpace: true,
        spaceChildren: [spaceChild(otherVoiceId)],
      );
      final otherVoice = mockRoom(id: otherVoiceId, displayName: '別スペースボイス');
      final users = <User>[mockUser('@bob:example.org', 'Bob')];
      final room = mockRoom();

      await pumpMemberList(
        tester,
        room: room,
        users: users,
        spaceId: spaceId,
        rooms: [space, otherSpace, otherVoice],
        voiceParticipants: {
          otherVoiceId: const [
            VoiceParticipant(
              userId: '@bob:example.org',
              deviceId: 'DEV_BOB',
              displayName: 'Bob',
            ),
          ],
        },
      );

      expect(find.text('Bob'), findsOneWidget);
      expect(find.text(l10n.shellInCall('別スペースボイス')), findsNothing);
    });

    testWidgets('ホームでは他スペースの VC 参加中を表示せず現在のルーム自身の通話だけ表示する', (tester) async {
      const otherSpaceId = '!space-a:example.org';
      const otherVoiceId = '!other-voice:example.org';

      final room = mockRoom(displayName: '現在のルーム');
      final otherSpace = mockRoom(
        id: otherSpaceId,
        isSpace: true,
        spaceChildren: [spaceChild(otherVoiceId)],
      );
      final otherVoice = mockRoom(id: otherVoiceId, displayName: '他スペースボイス');
      final users = <User>[
        mockUser('@alice:example.org', 'Alice'),
        mockUser('@bob:example.org', 'Bob'),
      ];

      await pumpMemberList(
        tester,
        room: room,
        users: users,
        rooms: [otherSpace, otherVoice],
        voiceParticipants: {
          kRoomId: const [
            VoiceParticipant(
              userId: '@alice:example.org',
              deviceId: 'DEV_ALICE',
              displayName: 'Alice',
            ),
          ],
          otherVoiceId: const [
            VoiceParticipant(
              userId: '@bob:example.org',
              deviceId: 'DEV_BOB',
              displayName: 'Bob',
            ),
          ],
        },
      );

      expect(find.text(l10n.shellInCall('現在のルーム')), findsOneWidget);
      expect(find.text(l10n.shellInCall('他スペースボイス')), findsNothing);
    });

    testWidgets('選択中スペースの範囲外ルームを表示中でも現在のルームの通話参加中を表示する', (tester) async {
      const spaceId = '!space:example.org';
      const unjoinedCategoryId = '!unjoined-category:example.org';
      const spaceVoiceId = '!space-voice:example.org';

      final room = mockRoom(displayName: '現在のルーム');
      final space = mockRoom(
        id: spaceId,
        isSpace: true,
        spaceChildren: [
          spaceChild(unjoinedCategoryId),
          spaceChild(spaceVoiceId),
        ],
      );
      final unjoinedCategory = mockRoom(
        id: unjoinedCategoryId,
        isSpace: true,
        membership: Membership.leave,
        spaceChildren: [spaceChild(kRoomId)],
      );
      final spaceVoice = mockRoom(id: spaceVoiceId, displayName: '選択スペースボイス');
      final users = <User>[
        mockUser('@alice:example.org', 'Alice'),
        mockUser('@bob:example.org', 'Bob'),
      ];

      await pumpMemberList(
        tester,
        room: room,
        users: users,
        spaceId: spaceId,
        rooms: [space, unjoinedCategory, spaceVoice],
        voiceParticipants: {
          kRoomId: const [
            VoiceParticipant(
              userId: '@alice:example.org',
              deviceId: 'DEV_ALICE',
              displayName: 'Alice',
            ),
          ],
          spaceVoiceId: const [
            VoiceParticipant(
              userId: '@bob:example.org',
              deviceId: 'DEV_BOB',
              displayName: 'Bob',
            ),
          ],
        },
      );

      expect(find.text(l10n.shellInCall('現在のルーム')), findsOneWidget);
      expect(find.text(l10n.shellInCall('選択スペースボイス')), findsNothing);
    });

    testWidgets('表示中に選択スペースを切り替えると通話参加中表示が新しいスコープへ更新される', (tester) async {
      const spaceAId = '!space-a:example.org';
      const spaceBId = '!space-b:example.org';
      const voiceAId = '!voice-a:example.org';
      const voiceBId = '!voice-b:example.org';

      final room = mockRoom(displayName: '現在のルーム');
      final spaceA = mockRoom(
        id: spaceAId,
        isSpace: true,
        spaceChildren: [spaceChild(kRoomId), spaceChild(voiceAId)],
      );
      final spaceB = mockRoom(
        id: spaceBId,
        isSpace: true,
        spaceChildren: [spaceChild(kRoomId), spaceChild(voiceBId)],
      );
      final voiceA = mockRoom(id: voiceAId, displayName: 'スペースAボイス');
      final voiceB = mockRoom(id: voiceBId, displayName: 'スペースBボイス');
      final users = <User>[
        mockUser('@alice:example.org', 'Alice'),
        mockUser('@bob:example.org', 'Bob'),
      ];

      final container = await pumpMemberList(
        tester,
        room: room,
        users: users,
        spaceId: spaceAId,
        rooms: [spaceA, spaceB, voiceA, voiceB],
        voiceParticipants: {
          voiceAId: const [
            VoiceParticipant(
              userId: '@alice:example.org',
              deviceId: 'DEV_ALICE',
              displayName: 'Alice',
            ),
          ],
          voiceBId: const [
            VoiceParticipant(
              userId: '@bob:example.org',
              deviceId: 'DEV_BOB',
              displayName: 'Bob',
            ),
          ],
        },
      );

      expect(find.text(l10n.shellInCall('スペースAボイス')), findsOneWidget);
      expect(find.text(l10n.shellInCall('スペースBボイス')), findsNothing);

      container.read(navProvider.notifier).selectSpace(spaceBId);
      await tester.pumpAndSettle();

      expect(find.text(l10n.shellInCall('スペースAボイス')), findsNothing);
      expect(find.text(l10n.shellInCall('スペースBボイス')), findsOneWidget);
    });
  });

  group('roomServerName', () {
    test('通常のドメインをそのまま返す', () {
      expect(roomServerName('!room:example.org'), 'example.org');
    });

    test('ポート付きドメインではポートまで含める', () {
      expect(roomServerName('!room:example.com:8448'), 'example.com:8448');
    });

    test('IPv6 リテラルを省略しない', () {
      expect(roomServerName('!room:[2001:db8::1]'), '[2001:db8::1]');
    });

    test('IPv6 リテラルとポートの組み合わせも省略しない', () {
      expect(roomServerName('!room:[2001:db8::1]:8448'), '[2001:db8::1]:8448');
    });

    test('Room v12 のドメインなしルーム ID では空文字を返す', () {
      expect(roomServerName('!abc123v12hash'), '');
    });
  });

  group('resolveRoomServerName', () {
    test('Room v1〜v11 ではルーム ID のドメインを最優先する', () {
      final room = mockRoom(
        id: '!room:origin.example',
        createSenderId: '@alice:creator.example',
        canonicalAlias: '#general:alias.example',
      );
      expect(resolveRoomServerName(room), 'origin.example');
    });

    test('Room v12 では m.room.create の送信者ドメインへフォールバックする', () {
      final room = mockRoom(
        id: '!v12hashroomid',
        createSenderId: '@alice:creator.example:8448',
        canonicalAlias: '#general:alias.example',
      );
      expect(resolveRoomServerName(room), 'creator.example:8448');
    });

    test('Room v12 で作成者イベントが未取得なら正規エイリアスのドメインを使う', () {
      final room = mockRoom(
        id: '!v12hashroomid',
        canonicalAlias: '#general:[2001:db8::1]:8448',
      );
      expect(resolveRoomServerName(room), '[2001:db8::1]:8448');
    });

    test('いずれからもドメインを取得できない場合は空文字を返す', () {
      final room = mockRoom(id: '!v12hashroomid');
      expect(resolveRoomServerName(room), '');
    });
  });

  group('RightColumn', () {
    testWidgets('ヘッダーにメンバータイトルを表示する', (tester) async {
      await pumpRightColumn(
        tester,
        room: mockRoom(),
        size: const Size(1200, 700),
      );

      expect(find.text(l10n.shellMembersTab), findsOneWidget);
    });

    testWidgets('コンパクトレイアウトでもヘッダーにメンバータイトルを表示する', (tester) async {
      await pumpRightColumn(
        tester,
        room: mockRoom(),
        size: const Size(800, 700),
      );

      expect(find.text(l10n.shellMembersTab), findsOneWidget);
    });
  });

  group('NavController right panel', () {
    test('スレッドからメンバーへ切り替えると threadRootId をクリアする', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final nav = container.read(navProvider.notifier);

      nav.openRoom(kRoomId);
      nav.openThread(r'$root');
      expect(container.read(navProvider).rightPanel, RightPanel.thread);

      nav.setRightPanel(RightPanel.members);
      final state = container.read(navProvider);
      expect(state.rightPanel, RightPanel.members);
      expect(state.threadRootId, isNull);
      expect(state.showRightPanel, isTrue);
    });

    test('スレッドのルートが無い状態でスレッドを指定してもメンバー一覧として扱う', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final nav = container.read(navProvider.notifier);

      nav.openRoom(kRoomId);
      nav.setRightPanel(RightPanel.thread);
      final state = container.read(navProvider);
      expect(state.rightPanel, RightPanel.members);
      expect(state.threadRootId, isNull);
      expect(state.showRightPanel, isTrue);
    });

    test('setThreadPaneWidth は許容範囲へクランプされルーム切替でも維持される', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final nav = container.read(navProvider.notifier);

      expect(container.read(navProvider).threadPaneWidth, MvSize.threadPane);
      nav.setThreadPaneWidth(500);
      expect(container.read(navProvider).threadPaneWidth, 500.0);

      nav.openRoom(kRoomId);
      expect(container.read(navProvider).threadPaneWidth, 500.0);

      nav.setThreadPaneWidth(100);
      expect(container.read(navProvider).threadPaneWidth, MvSize.threadPaneMin);

      nav.setThreadPaneWidth(999);
      expect(container.read(navProvider).threadPaneWidth, MvSize.threadPaneMax);
    });
  });

  group('clampThreadPaneWidth', () {
    test('最小 280〜最大 640 にクランプされ NaN は既定値にフォールバックする', () {
      expect(clampThreadPaneWidth(100), MvSize.threadPaneMin);
      expect(clampThreadPaneWidth(900), MvSize.threadPaneMax);
      expect(clampThreadPaneWidth(420), 420.0);
      expect(clampThreadPaneWidth(double.nan), MvSize.threadPane);
      expect(clampThreadPaneWidth(double.infinity), MvSize.threadPaneMax);
      expect(
        clampThreadPaneWidth(double.negativeInfinity),
        MvSize.threadPaneMin,
      );
    });

    test('利用可能幅が狭い場合は maxAvailable で上限が制限され最小幅を下回らない', () {
      expect(clampThreadPaneWidth(500, maxAvailable: 340), 340.0);
      expect(
        clampThreadPaneWidth(500, maxAvailable: 200),
        MvSize.threadPaneMin,
      );
      expect(clampThreadPaneWidth(double.nan, maxAvailable: 310), 310.0);
      expect(clampThreadPaneWidth(420, maxAvailable: double.nan), 420.0);
    });
  });

  group('RoomInfoWidget', () {
    testWidgets('ラベルの長さが違っても値は右揃えで一致する', (tester) async {
      await pumpRoomInfo(tester, room: mockRoom());

      final labels = [
        find.text(l10n.shellEncryption),
        find.text('RTC SFU'),
        find.text(l10n.shellServer),
      ];
      final values = [
        find.text(l10n.shellEncryptionMegolm),
        find.text('LiveKit（E2EE）'),
        find.text('example.org'),
      ];
      for (final label in labels) {
        expect(label, findsOneWidget);
      }
      for (final value in values) {
        expect(value, findsOneWidget);
      }

      // ラベルは左揃え。
      final labelLeft = tester.getTopLeft(labels.first).dx;
      for (final label in labels.skip(1)) {
        expect(tester.getTopLeft(label).dx, closeTo(labelLeft, 0.1));
      }

      // 値はカードの右端に揃い、長い値は省略される設定になっている。
      final rightEdges = [
        for (final value in values) tester.getTopRight(value).dx,
      ];
      for (final right in rightEdges.skip(1)) {
        expect(right, closeTo(rightEdges.first, 0.1));
      }
      for (final value in values) {
        final text = tester.widget<Text>(value);
        expect(text.textAlign, TextAlign.right);
        expect(text.overflow, TextOverflow.ellipsis);
        expect(text.maxLines, 1);
      }
    });

    testWidgets('Room v12 ルームでは作成者のサーバー名を表示する', (tester) async {
      final room = mockRoom(
        id: '!v12hashroomid',
        createSenderId: '@alice:b.example',
      );
      await pumpRoomInfo(tester, room: room);

      expect(find.text(l10n.shellServer), findsOneWidget);
      expect(find.text('b.example'), findsOneWidget);
    });

    testWidgets('どの情報からもサーバー名を取得できない場合は不明と表示する', (tester) async {
      final room = mockRoom(id: '!v12hashroomid');
      await pumpRoomInfo(tester, room: room);

      expect(find.text(l10n.shellServer), findsOneWidget);
      expect(find.text(l10n.shellServerUnknown), findsOneWidget);
    });
  });
}
