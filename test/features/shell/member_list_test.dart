// ルーム情報のサーバー名表示に関する回帰テスト（Issue #25）。
//
// ポート付きドメインや IPv6 リテラルでも、サーバー名が途中で
// 省略されずに表示されることを確認する。

import 'package:flutter_test/flutter_test.dart';
import 'package:matrix_voice/features/shell/member_list.dart';

void main() {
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
  });
}
