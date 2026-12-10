// mxc:// の画像を表示する（認証付きメディア MSC3916 に対応）。

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../core/client_manager.dart';

final _thumbCache = <String, Future<Uri>>{};

Future<Uri> _thumbnailUri(Client client, Uri mxc, int size) =>
    _thumbCache.putIfAbsent('$mxc@$size', () => mxc.getThumbnailUri(
          client,
          width: size,
          height: size,
          method: ThumbnailMethod.crop,
        ));

class MxcImage extends ConsumerWidget {
  const MxcImage({
    super.key,
    required this.uri,
    required this.size,
    this.fit = BoxFit.cover,
    this.placeholder,
  });

  final Uri uri;

  /// 取得するサムネイルの一辺（論理ピクセル）。
  final double size;
  final BoxFit fit;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(clientProvider);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = (size * dpr).round().clamp(32, 800);
    final fallback = placeholder ?? const SizedBox.shrink();
    return FutureBuilder<Uri>(
      future: _thumbnailUri(client, uri, px),
      builder: (context, snap) {
        final http = snap.data;
        if (http == null || http.toString().isEmpty) return fallback;
        return CachedNetworkImage(
          imageUrl: http.toString(),
          cacheKey: '$uri@$px',
          httpHeaders: {
            if (client.accessToken != null)
              'authorization': 'Bearer ${client.accessToken}',
          },
          fit: fit,
          fadeInDuration: const Duration(milliseconds: 120),
          placeholder: (_, _) => fallback,
          errorWidget: (_, _, _) => fallback,
        );
      },
    );
  }
}
