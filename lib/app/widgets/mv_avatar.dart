// アバター（画像がなければ頭文字）。発話中リング・ステータスドット付き。

import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'mxc_image.dart';

enum PresenceDot { none, online, idle, offline }

class MvAvatar extends StatelessWidget {
  const MvAvatar({
    super.key,
    required this.name,
    required this.seed,
    this.mxc,
    this.size = 32,
    this.speaking = false,
    this.presence = PresenceDot.none,
    this.dim = false,
    this.square = false,
  });

  final String name;

  /// 色を決める種（ユーザー ID やルーム ID）。
  final String seed;
  final Uri? mxc;
  final double size;

  /// 発話中を示すライムグリーンのリング。
  final bool speaking;
  final PresenceDot presence;

  /// オフラインなどで薄く表示する。
  final bool dim;

  /// サーバーアイコン用の角丸四角。
  final bool square;

  static String initialsOf(String name) {
    final s = name.trim().replaceFirst(RegExp(r'^[@#!+]'), '');
    if (s.isEmpty) return '?';
    final first = String.fromCharCodes(s.runes.take(1));
    // ASCII の単語なら 1 文字、それ以外（日本語など）も 1 文字。
    return first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final color = MvColors.avatarColorFor(seed);
    final shape = square
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(size * 0.3))
        : const CircleBorder();
    final fallback = Container(
      color: color,
      alignment: Alignment.center,
      child: Text(
        initialsOf(name),
        style: TextStyle(
          color: MvColors.onAccent,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.42,
        ),
      ),
    );
    Widget avatar = SizedBox.square(
      dimension: size,
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape),
        child: mxc == null
            ? fallback
            : MxcImage(uri: mxc!, size: size, placeholder: fallback),
      ),
    );
    if (dim) avatar = Opacity(opacity: 0.45, child: avatar);

    if (speaking) {
      avatar = Container(
        padding: const EdgeInsets.all(2),
        decoration: ShapeDecoration(
          shape: square
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(size * 0.34),
                  side: const BorderSide(color: MvColors.accentBright, width: 2))
              : const CircleBorder(
                  side: BorderSide(color: MvColors.accentBright, width: 2)),
        ),
        child: avatar,
      );
    }

    if (presence == PresenceDot.none) return avatar;
    final dotColor = switch (presence) {
      PresenceDot.online => MvColors.online,
      PresenceDot.idle => MvColors.idle,
      _ => MvColors.textDim,
    };
    final dot = size * 0.32;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        avatar,
        Positioned(
          right: -1,
          bottom: -1,
          child: Container(
            width: dot,
            height: dot,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              border: Border.all(color: MvColors.card, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
