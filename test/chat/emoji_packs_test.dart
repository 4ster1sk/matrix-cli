// 画像パック（stable / legacy）の解釈と、ルームごとの収集のテスト。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix_voice/core/app_config.dart';
import 'package:matrix_voice/core/client_manager.dart';
import 'package:matrix_voice/features/chat/emoji_packs.dart';
import 'package:matrix_voice/features/chat/emoji_packs_provider.dart';
import 'package:mocktail/mocktail.dart';

class _MockClient extends Mock implements Client {}

class _MockRoom extends Mock implements Room {}

const _roomId = RoomId('!room:example.org');

Map<String, Object?> _image(
  String url, {
  String? body,
  List<String>? usage,
  Map<String, Object?>? info,
}) => {'url': url, 'body': ?body, 'usage': ?usage, 'info': ?info};

void main() {
  group('parseEmojiPack', () {
    test('stable の images を読む', () {
      final pack = parseEmojiPack(
        {
          'pack': {
            'display_name': 'My Pack',
            'avatar_url': 'mxc://example.org/pack',
          },
          'images': {
            'wave': _image(
              'mxc://example.org/wave',
              body: 'waving hand',
              info: {'w': 64, 'h': 32, 'mimetype': 'image/webp'},
            ),
            'smile': _image('mxc://example.org/smile'),
          },
        },
        id: 'room|',
        slug: 'room',
      )!;

      expect(pack.displayName, 'My Pack');
      expect(pack.slug, 'room');
      expect(pack.avatar, Uri.parse('mxc://example.org/pack'));
      expect(pack.images, hasLength(2));

      final wave = pack.images.first;
      expect(wave.shortcode, 'wave');
      expect(wave.body, 'waving hand');
      expect(wave.width, 64);
      expect(wave.height, 32);
      expect(wave.animated, isTrue, reason: 'webp はアニメーション扱い');
      expect(wave.aspectRatio, 2);
      expect(wave.semanticsLabel, 'waving hand');
    });

    test('legacy の emoticons はキーの前後の : を除く', () {
      final pack = parseEmojiPack(
        {
          'emoticons': {
            ':wave:': _image('mxc://example.org/wave'),
            'no-colon': _image('mxc://example.org/no'),
          },
        },
        id: 'legacy',
        slug: 'room',
        fallbackDisplayName: 'Legacy Room',
      )!;

      expect(pack.displayName, 'Legacy Room');
      expect(pack.images.map((e) => e.shortcode), ['wave', 'no-colon']);
    });

    test('legacy の short（shortcode -> url）を読む', () {
      final pack = parseEmojiPack(
        {
          'short': {
            ':cat:': 'mxc://example.org/cat',
            'dog': 'mxc://example.org/dog',
          },
        },
        id: 'legacy-short',
        slug: 'room',
      )!;

      expect(pack.images.map((e) => e.shortcode), ['cat', 'dog']);
      expect(pack.images.first.mxc, Uri.parse('mxc://example.org/cat'));
    });

    test('usage はパック側・画像側の両方を見て emoticon だけ残す', () {
      final pack = parseEmojiPack(
        {
          'pack': {
            'usage': ['sticker'],
          },
          'images': {
            'sticker-only': _image('mxc://example.org/a'),
            'both': _image('mxc://example.org/b', usage: ['emoticon']),
          },
        },
        id: 'usage',
        slug: 'room',
      )!;

      expect(pack.images.map((e) => e.shortcode), ['both']);

      final emoticonPack = parseEmojiPack(
        {
          'pack': {
            'usage': ['emoticon'],
          },
          'images': {
            'inherits': _image('mxc://example.org/c'),
            'empty-is-both': _image('mxc://example.org/d', usage: []),
            'sticker-image': _image('mxc://example.org/e', usage: ['sticker']),
          },
        },
        id: 'usage2',
        slug: 'room',
      )!;

      expect(emoticonPack.images.map((e) => e.shortcode), [
        'inherits',
        'empty-is-both',
      ]);
    });

    test('usage 未指定は両方扱う', () {
      final pack = parseEmojiPack(
        {
          'images': {'a': _image('mxc://example.org/a')},
        },
        id: 'none',
        slug: 'room',
      )!;
      expect(pack.images, hasLength(1));
    });

    test('不正な URL・shortcode・壊れたエントリは 1 件ずつスキップする', () {
      final pack = parseEmojiPack(
        {
          'images': {
            'ok': _image('mxc://example.org/ok'),
            'https': _image('https://example.org/evil.png'),
            'empty-scheme': _image('example.org/no-scheme'),
            'bad shortcode!': _image('mxc://example.org/bad'),
            'broken': 'not-a-map',
            'missing-url': {'body': 'no url'},
          },
        },
        id: 'invalid',
        slug: 'room',
      )!;

      expect(pack.images.map((e) => e.shortcode), ['ok']);
    });

    test('壊れた JSON（Map でない）は null', () {
      expect(parseEmojiPack(null, id: 'x', slug: 'room'), isNull);
      expect(
        parseEmojiPack(['not', 'a', 'map'], id: 'x', slug: 'room'),
        isNull,
      );
      expect(
        parseEmojiPack({'images': 'nope'}, id: 'x', slug: 'room')!.images,
        isEmpty,
      );
    });

    test('animated は is_animated と gif/apng/webp の mimetype で判定する', () {
      EmojiImage parse(String code, Map<String, Object?> info) =>
          parseEmojiPack(
            {
              'images': {code: _image('mxc://example.org/$code', info: info)},
            },
            id: code,
            slug: 'room',
          )!.images.single;

      expect(parse('a', {'is_animated': true}).animated, isTrue);
      expect(parse('b', {'mimetype': 'image/gif'}).animated, isTrue);
      expect(
        parse('c', {'mimetype': 'image/APNG; charset=binary'}).animated,
        isTrue,
      );
      expect(parse('d', {'mimetype': 'image/png'}).animated, isFalse);
      expect(parse('e', {'w': 0, 'h': -1}).width, isNull);
    });
  });

  group('EmojiCatalog', () {
    EmojiPack pack(String slug, Map<String, String> images) => EmojiPack(
      id: slug,
      slug: slug,
      displayName: slug,
      images: [
        for (final entry in images.entries)
          EmojiImage(
            shortcode: entry.key,
            mxc: Uri.parse(entry.value),
            packId: slug,
            packDisplayName: slug,
          ),
      ],
    );

    test('重複 shortcode は収集順で先勝ち', () {
      final catalog = EmojiCatalog([
        pack('first', {'wave': 'mxc://example.org/first'}),
        pack('second', {'wave': 'mxc://example.org/second'}),
      ]);

      expect(
        catalog.resolve('wave')!.mxc,
        Uri.parse('mxc://example.org/first'),
      );
      expect(
        catalog.resolve('wave', pack: 'second')!.mxc,
        Uri.parse('mxc://example.org/second'),
      );
    });

    test(':pack~name: でパックを指定して解決できる', () {
      final catalog = EmojiCatalog([
        pack('my-pack', {'wave': 'mxc://example.org/my-wave'}),
        pack('other', {'wave': 'mxc://example.org/other-wave'}),
      ]);

      expect(
        catalog.resolve('wave', pack: 'my-pack')!.mxc,
        Uri.parse('mxc://example.org/my-wave'),
      );
      expect(catalog.resolve('wave', pack: 'missing'), isNull);
      expect(catalog.resolve('missing'), isNull);
    });

    test('mxc から逆引きでき、shortcodes を返す', () {
      final catalog = EmojiCatalog([
        pack('p', {'a': 'mxc://example.org/a'}),
      ]);
      expect(
        catalog.resolveByMxc(Uri.parse('mxc://example.org/a'))!.shortcode,
        'a',
      );
      expect(catalog.resolveByMxc(Uri.parse('mxc://example.org/b')), isNull);
      expect(catalog.shortcodes, {'a'});
      expect(EmojiCatalog.empty.isEmpty, isTrue);
      expect(EmojiCatalog.empty.signature, isEmpty);
    });

    test('signature は内容が同じなら同じで、画像が変わると変わる', () {
      final a = EmojiCatalog([
        pack('p', {'a': 'mxc://example.org/a'}),
      ]);
      final b = EmojiCatalog([
        pack('p', {'a': 'mxc://example.org/a'}),
      ]);
      final c = EmojiCatalog([
        pack('p', {'a': 'mxc://example.org/c'}),
      ]);
      expect(a.signature, b.signature);
      expect(c.signature, isNot(a.signature));
    });
  });

  group('emojiCatalogProvider', () {
    late _MockClient client;
    late _MockRoom room;

    setUp(() {
      client = _MockClient();
      room = _MockRoom();
      when(() => client.getRoomById(any())).thenReturn(null);
      when(() => client.getRoomById(_roomId)).thenReturn(room);
      when(() => client.rooms).thenReturn([]);
      when(() => client.accountData).thenReturn({});
      when(() => room.id).thenReturn(_roomId);
      when(() => room.membership).thenReturn(Membership.join);
      when(() => room.spaceParents).thenReturn([]);
      when(() => room.states).thenReturn({});
      when(() => room.getLocalizedDisplayname()).thenReturn('Room');
      when(() => room.avatar).thenReturn(null);
    });

    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [
          clientProvider.overrideWithValue(client),
          syncTickProvider.overrideWith((ref) => Stream.value(0)),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('参照先のルームが無い m.image_pack.rooms はスキップする', () {
      when(() => client.accountData).thenReturn({
        AppConfig.imagePackRoomsAccountDataType: BasicEvent(
          type: AppConfig.imagePackRoomsAccountDataType,
          content: {
            'rooms': {
              '!missing:example.org': {'': <String, Object?>{}},
            },
          },
        ),
      });

      final catalog = container().read(emojiCatalogProvider(_roomId));
      expect(catalog.isEmpty, isTrue);
    });

    test('現在のルームの stable / legacy パックを集める', () {
      when(() => room.states).thenReturn({
        AppConfig.imagePackEventType: {
          '': StrippedStateEvent(
            type: AppConfig.imagePackEventType,
            stateKey: '',
            senderId: const UserId('@alice:example.org'),
            content: {
              'pack': {'display_name': 'Stable Pack'},
              'images': {'wave': _image('mxc://example.org/stable-wave')},
            },
          ),
        },
        AppConfig.legacyRoomEmotesEventType: {
          'extra': StrippedStateEvent(
            type: AppConfig.legacyRoomEmotesEventType,
            stateKey: 'extra',
            senderId: const UserId('@alice:example.org'),
            content: {
              'emoticons': {':legacy:': _image('mxc://example.org/legacy')},
            },
          ),
        },
      });

      final catalog = container().read(emojiCatalogProvider(_roomId));
      expect(
        catalog.resolve('wave')!.mxc,
        Uri.parse('mxc://example.org/stable-wave'),
      );
      expect(
        catalog.resolve('legacy')!.mxc,
        Uri.parse('mxc://example.org/legacy'),
      );
      expect(catalog.resolve('wave', pack: 'room'), isNotNull);
      expect(catalog.resolve('legacy', pack: 'extra'), isNotNull);
    });
  });
}
