import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/features/spaces/space_tree.dart';
import 'package:matrix_voice/l10n/generated/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));

  SpaceRoomInfo room(
    String id,
    String name, {
    bool voice = false,
    bool joined = true,
  }) => SpaceRoomInfo(id: id, name: name, isVoice: voice, joined: joined);

  group('buildChannelTree', () {
    test('直下のルームをテキスト / ボイスの既定カテゴリに分ける', () {
      final rooms = {
        '!a': room('!a', '一般'),
        '!b': room('!b', '作業通話', voice: true),
        '!c': room('!c', '雑談'),
      };
      final space = const SpaceRoomInfo(
        id: '!s',
        name: '開発チーム',
        isSpace: true,
        children: [
          SpaceChildRef('!a'),
          SpaceChildRef('!b'),
          SpaceChildRef('!c'),
        ],
      );
      final tree = buildChannelTree(space, (id) => rooms[id], l10n: l10n);
      expect(tree.map((c) => c.id), ['default:text', 'default:voice']);
      expect(tree.map((c) => c.name), ['テキストチャンネル', 'ボイスチャンネル']);
      expect(tree[0].channels.map((c) => c.name), ['一般', '雑談']);
      expect(tree[1].channels.single.kind, ChannelKind.voice);
    });

    test('order があるものを先に辞書順、残りは名前順に並べる', () {
      final rooms = {
        for (final (id, name) in [
          ('!1', 'zeta'),
          ('!2', 'alpha'),
          ('!3', 'Beta'),
          ('!4', 'gamma'),
        ])
          id: room(id, name),
      };
      final space = const SpaceRoomInfo(
        id: '!s',
        name: 's',
        isSpace: true,
        children: [
          SpaceChildRef('!1', order: 'b'),
          SpaceChildRef('!2'),
          SpaceChildRef('!3'),
          SpaceChildRef('!4', order: 'a'),
        ],
      );
      final names = buildChannelTree(
        space,
        (id) => rooms[id],
        l10n: l10n,
      )[0].channels.map((c) => c.name);
      expect(names, ['gamma', 'zeta', 'alpha', 'Beta']);
    });

    test('不正な order（制御文字・51 文字以上）は order なしとして扱う', () {
      final rooms = {'!1': room('!1', 'b'), '!2': room('!2', 'a')};
      final space = SpaceRoomInfo(
        id: '!s',
        name: 's',
        isSpace: true,
        children: [
          SpaceChildRef('!1', order: 'x' * 51),
          const SpaceChildRef('!2', order: '\n'),
        ],
      );
      final names = buildChannelTree(
        space,
        (id) => rooms[id],
        l10n: l10n,
      )[0].channels.map((c) => c.name);
      expect(names, ['a', 'b']);
    });

    test('子スペースはカテゴリになり、孫スペースは展開しない', () {
      final rooms = <String, SpaceRoomInfo>{
        '!sub': const SpaceRoomInfo(
          id: '!sub',
          name: 'バックエンド',
          isSpace: true,
          children: [SpaceChildRef('!api'), SpaceChildRef('!grand')],
        ),
        '!api': room('!api', 'api'),
        '!grand': const SpaceRoomInfo(
          id: '!grand',
          name: '孫',
          isSpace: true,
          children: [SpaceChildRef('!deep')],
        ),
        '!deep': room('!deep', 'deep'),
      };
      const space = SpaceRoomInfo(
        id: '!s',
        name: 's',
        isSpace: true,
        children: [SpaceChildRef('!sub')],
      );
      final tree = buildChannelTree(space, (id) => rooms[id], l10n: l10n);
      final sub = tree.firstWhere((c) => c.id == '!sub');
      expect(sub.name, 'バックエンド');
      expect(sub.channels.map((c) => c.name), ['api']);
      expect(
        tree.expand((c) => c.channels).any((c) => c.name == 'deep'),
        isFalse,
      );
    });

    test('知らないルーム・重複・自分自身は無視し、未参加ルームは設定で除外できる', () {
      final rooms = {
        '!a': room('!a', 'a'),
        '!u': room('!u', 'unjoined', joined: false),
      };
      const space = SpaceRoomInfo(
        id: '!s',
        name: 's',
        isSpace: true,
        children: [
          SpaceChildRef('!a'),
          SpaceChildRef('!a'),
          SpaceChildRef('!missing'),
          SpaceChildRef('!u'),
        ],
      );
      expect(
        buildChannelTree(
          space,
          (id) => rooms[id],
          l10n: l10n,
        )[0].channels.map((c) => c.roomId),
        ['!a', '!u'],
      );
      expect(
        buildChannelTree(
          space,
          (id) => rooms[id],
          includeUnjoined: false,
          l10n: l10n,
        )[0].channels.map((c) => c.roomId),
        ['!a'],
      );
    });
  });
}
