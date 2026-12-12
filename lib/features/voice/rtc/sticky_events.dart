// MSC4354 スティッキーイベント（/sync の rooms.join[roomId].sticky.events）の抽出・バッファリング。
//
// matrix Dart SDK 20.0.0 の JoinedRoomUpdate は sticky セクションをパースしないため、
// /sync レスポンスを HTTP 層で透過的に観測し、MatrixRtcSessionManager へ供給する。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';
import 'package:meta/meta.dart';

import '../../../core/logging.dart';
import 'call_membership.dart';

/// `/sync` の `rooms.join[roomId].sticky.events` から抽出した 1 件のイベント。
@immutable
class StickySyncEvent {
  const StickySyncEvent({
    required this.roomId,
    required this.eventJson,
  });

  final String roomId;
  final Map<String, Object?> eventJson;

  String? get type => eventJson['type'] as String?;
  String? get sender => eventJson['sender'] as String?;
  String? get eventId => eventJson['event_id'] as String?;
  int? get originServerTs => (eventJson['origin_server_ts'] as num?)?.toInt();

  Map<String, Object?> get content {
    final c = eventJson['content'];
    return c is Map ? c.cast<String, Object?>() : const {};
  }

  /// MSC4354 の sticky key（暗号化イベント等では null になり得る）。
  String? get stickyKey {
    final k = content['sticky_key'] ?? content['msc4354_sticky_key'];
    return k is String ? k : null;
  }
}

/// `/sync` レスポンス JSON から全参加ルームのスティッキーイベントを抽出する。
List<StickySyncEvent> parseStickyEventsFromSyncJson(
  Map<String, Object?> syncJson,
) {
  final rooms = syncJson['rooms'];
  if (rooms is! Map) return const [];
  final join = rooms['join'];
  if (join is! Map) return const [];

  final result = <StickySyncEvent>[];
  for (final entry in join.entries) {
    final roomId = entry.key;
    final roomData = entry.value;
    if (roomId is! String || roomData is! Map) continue;

    for (final sectionKey in const [
      'sticky',
      'msc4354_sticky',
      'org.matrix.msc4354.sticky',
    ]) {
      final section = roomData[sectionKey];
      if (section is! Map) continue;
      final events = section['events'];
      if (events is! List) continue;
      for (final raw in events) {
        if (raw is! Map) continue;
        result.add(
          StickySyncEvent(
            roomId: roomId,
            eventJson: raw.cast<String, Object?>(),
          ),
        );
      }
    }
  }
  return result;
}

/// ASCII バイト列に `"sticky"` が含まれるかを軽量プリチェックする。
///
/// 大半の `/sync` レスポンスではスティッキーセクションが含まれないため、
/// メインアイソレートでの不要な `utf8.decode` + `jsonDecode` を避ける。
bool _containsStickyAscii(List<int> bytes) {
  // 's'=0x73, 't'=0x74, 'i'=0x69, 'c'=0x63, 'k'=0x6b, 'y'=0x79
  final end = bytes.length - 6;
  for (var i = 0; i <= end; i++) {
    if (bytes[i] == 0x73 &&
        bytes[i + 1] == 0x74 &&
        bytes[i + 2] == 0x69 &&
        bytes[i + 3] == 0x63 &&
        bytes[i + 4] == 0x6b &&
        bytes[i + 5] == 0x79) {
      return true;
    }
  }
  return false;
}

/// `/sync` から抽出したスティッキーイベントを保持・配信するコレクター。
///
/// `MatrixRtcSessionManager.start()` より前に到着したイベントもバッファからリプレイできる。
class StickySyncCollector {
  StickySyncCollector({this.maxEventsPerRoom = 200});

  static final Expando<StickySyncCollector> _byClient =
      Expando<StickySyncCollector>('StickySyncCollector');

  static void attach(Client client, StickySyncCollector collector) {
    _byClient[client] = collector;
  }

  static StickySyncCollector? forClient(Client client) => _byClient[client];

  final int maxEventsPerRoom;
  final Map<String, Map<String, StickySyncEvent>> _buffer = {};
  final _controller = StreamController<StickySyncEvent>.broadcast();
  bool _disposed = false;
  int _seq = 0;

  Stream<StickySyncEvent> get onStickyEvent => _controller.stream;

  Iterable<StickySyncEvent> get bufferedEvents sync* {
    for (final perRoom in _buffer.values) {
      yield* perRoom.values;
    }
  }

  List<StickySyncEvent> bufferedEventsFor(String roomId) =>
      List.unmodifiable(_buffer[roomId]?.values ?? const <StickySyncEvent>[]);

  /// `/sync` レスポンスのバイト列からスティッキーイベントを取り込む。
  void ingestSyncBytes(Uint8List bytes) {
    if (_disposed || bytes.isEmpty) return;
    try {
      List<int> raw = bytes;
      // gzip 圧縮のまま届いた場合のフォールバック（gzip マジックナンバー 0x1f 0x8b）。
      if (raw.length >= 2 && raw[0] == 0x1f && raw[1] == 0x8b) {
        raw = gzip.decode(raw);
      }
      if (!_containsStickyAscii(raw)) return;
      final decoded = jsonDecode(utf8.decode(raw, allowMalformed: true));
      if (decoded is! Map) return;
      ingestSyncJson(decoded.cast<String, Object?>());
    } on Object catch (e) {
      log('rtc').fine('sync レスポンスの sticky 解析をスキップしました: $e');
    }
  }

  void ingestSyncJson(Map<String, Object?> syncJson) {
    if (_disposed) return;
    final events = parseStickyEventsFromSyncJson(syncJson);
    for (final ev in events) {
      addEvent(ev);
    }
  }

  void addEvent(StickySyncEvent ev) {
    if (_disposed) return;
    final roomBuf = _buffer.putIfAbsent(ev.roomId, () => {});
    final key = _dedupeKey(ev);
    final existing = roomBuf[key];
    final prevTs = existing?.originServerTs;
    final nextTs = ev.originServerTs;
    if (prevTs != null && nextTs != null && prevTs > nextTs) {
      return;
    }
    roomBuf[key] = ev;
    while (roomBuf.length > maxEventsPerRoom) {
      roomBuf.remove(roomBuf.keys.first);
    }
    if (!_controller.isClosed) {
      _controller.add(ev);
    }
  }

  /// 有効期限（[kStickyDurationMs]）を過ぎたバッファ項目を削除する。
  void pruneExpired(int nowMs) {
    _buffer.removeWhere((_, roomBuf) {
      roomBuf.removeWhere((_, ev) {
        final ts = ev.originServerTs;
        return ts != null && ts + kStickyDurationMs <= nowMs;
      });
      return roomBuf.isEmpty;
    });
  }

  String _dedupeKey(StickySyncEvent ev) {
    final sk = ev.stickyKey;
    final sender = ev.sender;
    final type = ev.type;
    if (sk != null && sender != null && type != null) {
      return 'sk:$type|$sender|$sk';
    }
    final id = ev.eventId;
    if (id != null && id.isNotEmpty) return 'id:$id';
    return 'seq:${++_seq}';
  }

  void clearRoom(String roomId) {
    _buffer.remove(roomId);
  }

  void clear() {
    _buffer.clear();
  }

  Future<void> dispose() async {
    _disposed = true;
    _buffer.clear();
    await _controller.close();
  }
}

/// `/_matrix/client/*/sync` の 200 レスポンスのみ観測して [StickySyncCollector] へ渡す HTTP クライアント。
///
/// sync 以外の通信（メディア送受信など）はストリームをそのまま透過する。
class StickySyncHttpClient extends http.BaseClient {
  StickySyncHttpClient({
    required this.collector,
    http.Client? inner,
  }) : _inner = inner ?? http.Client();

  final StickySyncCollector collector;
  final http.Client _inner;

  static bool isSyncPath(String path) =>
      path.endsWith('/_matrix/client/v3/sync') ||
      path.endsWith('/_matrix/client/r0/sync');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (request.method != 'GET' ||
        response.statusCode != 200 ||
        !isSyncPath(request.url.path)) {
      return response;
    }
    final bytes = await response.stream.toBytes();
    collector.ingestSyncBytes(bytes);
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}
