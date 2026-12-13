import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/features/chat/emoji_only.dart';

void main() {
  group('emojiOnlyCount', () {
    test('ひらがな・カタカナ・全角記号は絵文字ではない（#86）', () {
      for (final s in [
        'あ',
        'てす',
        'てすと',
        'テスト',
        'ー',
        '〜',
        '、。',
        '「」',
        '亜',
        'tes',
      ]) {
        expect(emojiOnlyCount(s), isNull, reason: s);
        expect(isJumboEmoji(s), isFalse, reason: s);
      }
    });

    test('絵文字だけなら書記素クラスタ単位で数える', () {
      expect(emojiOnlyCount('😀'), 1);
      expect(emojiOnlyCount('😀 😀'), 2);
      expect(emojiOnlyCount('👍🏽'), 1); // 肌の色の修飾
      expect(emojiOnlyCount('👨‍👩‍👧'), 1); // ZWJ シーケンス
      expect(emojiOnlyCount('🇯🇵'), 1); // 国旗
      expect(emojiOnlyCount('1️⃣'), 1); // キーキャップ
      expect(emojiOnlyCount('❤️'), 1);
      expect(emojiOnlyCount('❤'), 1);
      expect(emojiOnlyCount(' 🎉\n'), 1);
    });

    test('テキスト用の記号は絵文字ではない', () {
      for (final s in ['★', '☆', '♪', '♫', '※', '→', '○', '■']) {
        expect(emojiOnlyCount(s), isNull, reason: s);
      }
    });

    test('絵文字としても使う記号は異体字セレクタの有無によらず 1 個', () {
      for (final s in ['©', '©️', '™', '™️', '❤', '❤️', '#️⃣']) {
        expect(emojiOnlyCount(s), 1, reason: s);
      }
    });

    test('文字が混ざっていれば null', () {
      expect(emojiOnlyCount('あ😀'), isNull);
      expect(emojiOnlyCount('ok 👍'), isNull);
      expect(emojiOnlyCount('1'), isNull);
    });

    test('空や空白だけは null', () {
      expect(emojiOnlyCount(''), isNull);
      expect(emojiOnlyCount('  \n'), isNull);
    });
  });

  test('isJumboEmoji は 3 個まで', () {
    expect(isJumboEmoji('😀😀😀'), isTrue);
    expect(isJumboEmoji('😀😀😀😀'), isFalse);
  });
}
