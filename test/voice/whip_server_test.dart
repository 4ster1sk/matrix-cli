// OBS を受け付ける WHIP サーバーのテスト。
//
// 認証、メソッド、Content-Type、ボディサイズ、同時セッション数、
// 待受けの開始と停止、トークンをログへ出さないことを確かめる。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:sardry/features/voice/whip/whip_models.dart';
import 'package:sardry/features/voice/whip/whip_server.dart';

class _FakeSession implements WhipServerSession {
  _FakeSession(this.answerSdp);

  @override
  final String answerSdp;

  final Completer<void> _done = Completer<void>();

  int closeCalls = 0;

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> close() async {
    closeCalls++;
    if (!_done.isCompleted) _done.complete();
  }

  void endFromClient() {
    if (!_done.isCompleted) _done.complete();
  }
}

class _FakeFactory implements WhipSessionFactory {
  final List<String> offers = [];
  final List<_FakeSession> sessions = [];

  @override
  Future<WhipServerSession> create(String offerSdp) async {
    offers.add(offerSdp);
    final session = _FakeSession('v=0\r\nanswer\r\n');
    sessions.add(session);
    return session;
  }
}

class _DeferredFactory implements WhipSessionFactory {
  final List<String> offers = [];
  final List<Completer<WhipServerSession>> creates = [];

  @override
  Future<WhipServerSession> create(String offerSdp) {
    offers.add(offerSdp);
    final completer = Completer<WhipServerSession>();
    creates.add(completer);
    return completer.future;
  }
}

class _ThrowingFactory implements WhipSessionFactory {
  _ThrowingFactory(this.error);

  final Object error;

  @override
  Future<WhipServerSession> create(String offerSdp) async => throw error;
}

class _FixedFactory implements WhipSessionFactory {
  _FixedFactory(this.session);

  final WhipServerSession session;

  @override
  Future<WhipServerSession> create(String offerSdp) async => session;
}

class _SlowCloseSession implements WhipServerSession {
  _SlowCloseSession(this.answerSdp);

  @override
  final String answerSdp;

  final Completer<void> _done = Completer<void>();
  final Completer<void> _closeGate = Completer<void>();
  int closeCalls = 0;

  @override
  Future<void> get done => _done.future;

  void releaseClose() {
    if (!_closeGate.isCompleted) _closeGate.complete();
  }

  @override
  Future<void> close() async {
    closeCalls++;
    await _closeGate.future;
    if (!_done.isCompleted) _done.complete();
  }
}

const _token = 'Zm9vYmFyLWJhc2U2NGxpa2UtdG9rZW4';

class _Client {
  _Client._(this._http, this._port);

  static Future<_Client> connect(int port) async =>
      _Client._(HttpClient(), port);

  final HttpClient _http;
  final int _port;

  Future<HttpClientResponse> request(
    String method,
    String path, {
    String? token,
    String scheme = 'Bearer',
    String contentType = 'application/sdp',
    String body = 'v=0\r\noffer\r\n',
  }) async {
    final request = await _http.openUrl(
      method,
      Uri.parse('http://127.0.0.1:$_port$path'),
    );
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, '$scheme $token');
    }
    if (body.isNotEmpty) {
      request.headers.contentType = ContentType.parse(contentType);
      request.write(body);
    }
    return request.close();
  }

  Future<void> close() async => _http.close(force: true);
}

Future<String> _bodyOf(HttpClientResponse response) =>
    response.transform(utf8.decoder).join();

void main() {
  WhipServer? server;
  _FakeFactory? factory;
  _Client? client;

  Future<_FakeFactory> startServer({
    WhipConfig config = const WhipConfig(port: 0, token: _token),
    WhipSessionFactory? whipFactory,
  }) async {
    final localFactory = _FakeFactory();
    final localServer = WhipServer(
      config: config,
      sessionFactory: whipFactory ?? localFactory,
    );
    await localServer.start();
    server = localServer;
    factory = localFactory;
    client = await _Client.connect(localServer.boundPort!);
    return localFactory;
  }

  tearDown(() async {
    await client?.close();
    client = null;
    await server?.stop();
    server = null;
    factory = null;
  });

  group('既定値', () {
    test('既定のポートは 15944', () {
      expect(kDefaultWhipPort, 15944);
    });
  });

  group('POST /whip', () {
    test('トークンが正しければ 201 と Location を返す', () async {
      await startServer();
      final response = await client!.request('POST', '/whip', token: _token);
      expect(response.statusCode, HttpStatus.created);
      expect(
        response.headers.value(HttpHeaders.locationHeader),
        startsWith('/whip/'),
      );
      expect(response.headers.contentType?.mimeType, 'application/sdp');
      expect(await _bodyOf(response), contains('answer'));
      expect(factory!.offers.single, contains('offer'));
    });

    test('トークン無しは 401', () async {
      await startServer();
      final response = await client!.request('POST', '/whip');
      expect(response.statusCode, HttpStatus.unauthorized);
      expect(
        response.headers.value(HttpHeaders.wwwAuthenticateHeader),
        contains('Bearer'),
      );
      expect(factory!.offers, isEmpty);
    });

    test('トークン違いと長さ違いは 401', () async {
      await startServer();
      for (final token in [_token.substring(0, 10), '${_token}XX', '']) {
        final response = await client!.request('POST', '/whip', token: token);
        expect(response.statusCode, HttpStatus.unauthorized, reason: token);
      }
      final scheme = await client!.request('POST', '/whip', token: null);
      expect(scheme.statusCode, HttpStatus.unauthorized);
      expect(factory!.offers, isEmpty);
    });

    test('Bearer scheme は大文字小文字を区別しない', () async {
      await startServer();
      for (final scheme in ['bearer', 'BEARER', 'BeArEr']) {
        final response = await client!.request(
          'POST',
          '/whip',
          token: _token,
          scheme: scheme,
        );
        expect(response.statusCode, HttpStatus.created, reason: scheme);
        final location = response.headers.value(HttpHeaders.locationHeader)!;
        await _bodyOf(response);
        await client!.request('DELETE', location, token: _token);
      }
      expect(factory!.offers, hasLength(3));
    });

    test('Content-Type が application/sdp でなければ 415', () async {
      await startServer();
      final response = await client!.request(
        'POST',
        '/whip',
        token: _token,
        contentType: 'application/json',
      );
      expect(response.statusCode, HttpStatus.unsupportedMediaType);
      expect(factory!.offers, isEmpty);
    });

    test('ボディが 64 KiB を越えると 413', () async {
      await startServer();
      final response = await client!.request(
        'POST',
        '/whip',
        token: _token,
        body: 'a' * (kWhipMaxBodyBytes + 1),
      );
      expect(response.statusCode, HttpStatus.requestEntityTooLarge);
      expect(factory!.offers, isEmpty);
    });

    test('ボディがタイムアウトすると 408 を返して接続を閉じる', () async {
      final localFactory = _FakeFactory();
      final localServer = WhipServer(
        config: const WhipConfig(port: 0, token: _token),
        sessionFactory: localFactory,
        bodyTimeout: const Duration(milliseconds: 50),
      );
      await localServer.start();
      server = localServer;
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        localServer.boundPort!,
      );
      addTearDown(socket.destroy);
      socket.write(
        'POST /whip HTTP/1.1\r\n'
        'Host: 127.0.0.1\r\n'
        'Authorization: Bearer $_token\r\n'
        'Content-Type: application/sdp\r\n'
        'Content-Length: 10\r\n'
        '\r\n'
        'v',
      );
      await socket.flush();
      final response = await utf8.decoder
          .bind(socket)
          .join()
          .timeout(const Duration(seconds: 2));
      expect(response, contains('408'));
      expect(localFactory.offers, isEmpty);
    });

    test('タイムアウト後に完了したセッションは閉じ、既存セッションを壊さない', () async {
      final deferred = _DeferredFactory();
      final accepted = <WhipServerSession>[];
      final localServer = WhipServer(
        config: const WhipConfig(port: 0, token: _token),
        sessionFactory: deferred,
        sessionCreateTimeout: const Duration(milliseconds: 50),
        onSessionAccepted: (session) async {
          accepted.add(session);
          return true;
        },
      );
      await localServer.start();
      server = localServer;
      client = await _Client.connect(localServer.boundPort!);

      final timedOut = await client!.request('POST', '/whip', token: _token);
      expect(timedOut.statusCode, HttpStatus.gatewayTimeout);
      await _bodyOf(timedOut);
      expect(deferred.creates, hasLength(1));
      expect(accepted, isEmpty);

      final secondFuture = client!.request('POST', '/whip', token: _token);
      for (var i = 0; i < 100 && deferred.creates.length < 2; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final active = _FakeSession('v=0\r\nanswer\r\n');
      deferred.creates[1].complete(active);
      final second = await secondFuture;
      expect(second.statusCode, HttpStatus.created);
      final location = second.headers.value(HttpHeaders.locationHeader)!;
      await _bodyOf(second);
      expect(accepted, hasLength(1));
      expect(identical(accepted.single, active), isTrue);

      // タイムアウトした古い作成が遅れて完了しても受理・採用されず閉じる。
      final late = _FakeSession('v=0\r\nanswer\r\n');
      deferred.creates[0].complete(late);
      for (var i = 0; i < 100 && late.closeCalls == 0; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(late.closeCalls, 1);
      expect(active.closeCalls, 0);
      expect(accepted, hasLength(1));
      expect(identical(accepted.single, active), isTrue);

      final deleted = await client!.request('DELETE', location, token: _token);
      expect(deleted.statusCode, HttpStatus.ok);
      await _bodyOf(deleted);
      expect(active.closeCalls, 1);
    });

    test('セッションが 1 つのとき 2 本目は 409', () async {
      await startServer();
      final first = await client!.request('POST', '/whip', token: _token);
      expect(first.statusCode, HttpStatus.created);
      await _bodyOf(first);
      final second = await client!.request('POST', '/whip', token: _token);
      expect(second.statusCode, HttpStatus.conflict);
      await _bodyOf(second);
      expect(factory!.offers.length, 1);
    });

    test('セッションが終わると再受け付けする', () async {
      await startServer();
      final first = await client!.request('POST', '/whip', token: _token);
      await _bodyOf(first);
      factory!.sessions.single.endFromClient();
      await factory!.sessions.single.done;
      await Future<void>.delayed(Duration.zero);
      final second = await client!.request('POST', '/whip', token: _token);
      expect(second.statusCode, HttpStatus.created);
      await _bodyOf(second);
    });

    test('不正なオファーは 400', () async {
      await startServer(
        whipFactory: _ThrowingFactory(const FormatException('bad sdp')),
      );
      final response = await client!.request('POST', '/whip', token: _token);
      expect(response.statusCode, HttpStatus.badRequest);
    });

    test('対応外コーデックのオファーは 406', () async {
      await startServer(
        whipFactory: _ThrowingFactory(
          WhipUnsupportedVideoCodecException(['vp8', 'red']),
        ),
      );
      final response = await client!.request('POST', '/whip', token: _token);
      expect(response.statusCode, HttpStatus.notAcceptable);
    });

    test('PlatformException のネゴシエーション失敗は 400', () async {
      await startServer(
        whipFactory: _ThrowingFactory(
          PlatformException(code: 'negotiation', message: 'bad offer'),
        ),
      );
      final response = await client!.request('POST', '/whip', token: _token);
      expect(response.statusCode, HttpStatus.badRequest);
    });

    test('その他のネゴシエーション失敗も 400 (500 にしない)', () async {
      await startServer(
        whipFactory: _ThrowingFactory(StateError('negotiation failed')),
      );
      final response = await client!.request('POST', '/whip', token: _token);
      expect(response.statusCode, HttpStatus.badRequest);
    });

    test('セッション作成のタイムアウトは 504', () async {
      final deferred = _DeferredFactory();
      final localServer = WhipServer(
        config: const WhipConfig(port: 0, token: _token),
        sessionFactory: deferred,
        sessionCreateTimeout: const Duration(milliseconds: 50),
      );
      await localServer.start();
      server = localServer;
      client = await _Client.connect(localServer.boundPort!);
      final response = await client!.request('POST', '/whip', token: _token);
      expect(response.statusCode, HttpStatus.gatewayTimeout);
      await _bodyOf(response);
    });

    test('セッション作成中の 2 本目の POST は 409 になる', () async {
      final deferred = _DeferredFactory();
      await startServer(whipFactory: deferred);
      final first = client!.request('POST', '/whip', token: _token);
      for (var i = 0; i < 100 && deferred.creates.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(deferred.creates, hasLength(1));

      final second = await client!.request('POST', '/whip', token: _token);
      expect(second.statusCode, HttpStatus.conflict);
      await _bodyOf(second);
      expect(deferred.creates, hasLength(1));

      deferred.creates.single.complete(_FakeSession('v=0\r\nanswer\r\n'));
      final firstResponse = await first;
      expect(firstResponse.statusCode, HttpStatus.created);
      await _bodyOf(firstResponse);
      expect(deferred.offers, hasLength(1));
    });

    test('Location の ID で DELETE できる', () async {
      await startServer();
      final created = await client!.request('POST', '/whip', token: _token);
      final location = created.headers.value(HttpHeaders.locationHeader)!;
      await _bodyOf(created);
      final deleted = await client!.request('DELETE', location, token: _token);
      expect(deleted.statusCode, HttpStatus.ok);
      await _bodyOf(deleted);
      expect(factory!.sessions.single.closeCalls, 1);
      final again = await client!.request('POST', '/whip', token: _token);
      expect(again.statusCode, HttpStatus.created);
      await _bodyOf(again);
    });
  });

  group('DELETE /whip/<id>', () {
    test('トークン無しは 401', () async {
      await startServer();
      final created = await client!.request('POST', '/whip', token: _token);
      final location = created.headers.value(HttpHeaders.locationHeader)!;
      await _bodyOf(created);
      final deleted = await client!.request('DELETE', location);
      expect(deleted.statusCode, HttpStatus.unauthorized);
      await _bodyOf(deleted);
      expect(factory!.sessions.single.closeCalls, 0);
    });

    test('知らない ID は 404', () async {
      await startServer();
      final deleted = await client!.request(
        'DELETE',
        '/whip/deadbeef',
        token: _token,
      );
      expect(deleted.statusCode, HttpStatus.notFound);
    });
  });

  group('その他のメソッドとパス', () {
    test('PATCH は 405 と Allow を返す', () async {
      await startServer();
      final created = await client!.request('POST', '/whip', token: _token);
      final location = created.headers.value(HttpHeaders.locationHeader)!;
      await _bodyOf(created);
      final patched = await client!.request('PATCH', location, token: _token);
      expect(patched.statusCode, HttpStatus.methodNotAllowed);
      expect(
        patched.headers.value(HttpHeaders.allowHeader),
        'DELETE, GET, OPTIONS',
      );
    });

    test('OPTIONS は 200 と Allow と Accept-Post だけを返し CORS は返さない', () async {
      await startServer();
      final response = await client!.request('OPTIONS', '/whip', body: '');
      expect(response.statusCode, HttpStatus.ok);
      final allow = response.headers.value(HttpHeaders.allowHeader)!;
      expect(allow, contains('POST'));
      expect(allow, contains('GET'));
      expect(allow, isNot(contains('PATCH')));
      expect(response.headers.value('Accept-Post'), 'application/sdp');
      expect(response.headers.value('Access-Control-Allow-Origin'), isNull);
      expect(response.headers.value('Access-Control-Allow-Methods'), isNull);
      expect(response.headers.value('Access-Control-Allow-Headers'), isNull);
      expect(response.headers.value('Access-Control-Expose-Headers'), isNull);

      // 存在しないセッションの OPTIONS は 404。
      final unknown = await client!.request('OPTIONS', '/whip/abc', body: '');
      expect(unknown.statusCode, HttpStatus.notFound);
      await _bodyOf(unknown);

      final created = await client!.request('POST', '/whip', token: _token);
      final location = created.headers.value(HttpHeaders.locationHeader)!;
      await _bodyOf(created);
      final session = await client!.request('OPTIONS', location, body: '');
      expect(session.statusCode, HttpStatus.ok);
      final sessionAllow = session.headers.value(HttpHeaders.allowHeader)!;
      expect(sessionAllow, contains('DELETE'));
      expect(sessionAllow, contains('GET'));
      expect(sessionAllow, isNot(contains('POST')));
      expect(sessionAllow, isNot(contains('PATCH')));
      expect(session.headers.value('Accept-Post'), 'application/sdp');
      expect(session.headers.value('Access-Control-Allow-Origin'), isNull);
    });

    test('不明なパスは 404', () async {
      await startServer();
      final response = await client!.request(
        'POST',
        '/whip/x/y',
        token: _token,
      );
      expect(response.statusCode, HttpStatus.notFound);
      await _bodyOf(response);
    });

    test('GET は endpoint で 204、セッションは認証付きで 204/404 を返す', () async {
      await startServer();
      final endpoint = await client!.request('GET', '/whip', body: '');
      expect(endpoint.statusCode, HttpStatus.noContent);
      expect(await _bodyOf(endpoint), isEmpty);

      final created = await client!.request('POST', '/whip', token: _token);
      final location = created.headers.value(HttpHeaders.locationHeader)!;
      await _bodyOf(created);
      final unauthorized = await client!.request('GET', location, body: '');
      expect(unauthorized.statusCode, HttpStatus.unauthorized);
      await _bodyOf(unauthorized);
      final session = await client!.request(
        'GET',
        location,
        token: _token,
        body: '',
      );
      expect(session.statusCode, HttpStatus.noContent);
      expect(await _bodyOf(session), isEmpty);

      final unknown = await client!.request(
        'GET',
        '/whip/unknown',
        token: _token,
        body: '',
      );
      expect(unknown.statusCode, HttpStatus.notFound);
      await _bodyOf(unknown);
    });
  });

  group('待受けの開始と停止', () {
    test('既定ポートが使用中なら WhipPortInUseException', () async {
      final squatter = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => squatter.close());
      final whip = WhipServer(
        config: WhipConfig(port: squatter.port, token: _token),
        sessionFactory: _FakeFactory(),
      );
      addTearDown(() => whip.stop());
      await expectLater(whip.start(), throwsA(isA<WhipPortInUseException>()));
    });

    test('停止中は接続を拒否する', () async {
      await startServer();
      final port = server!.boundPort!;
      await server!.stop();
      expect(server!.boundPort, isNull);
      final probe = HttpClient();
      addTearDown(() => probe.close(force: true));
      await expectLater(
        probe
            .openUrl('POST', Uri.parse('http://127.0.0.1:$port/whip'))
            .then((request) => request.close()),
        throwsA(isA<SocketException>()),
      );
    });

    test('stop はセッション作成中の POST が完了してもセッションを閉じる', () async {
      final deferred = _DeferredFactory();
      final localServer = WhipServer(
        config: const WhipConfig(port: 0, token: _token),
        sessionFactory: deferred,
      );
      await localServer.start();
      server = localServer;
      client = await _Client.connect(localServer.boundPort!);
      final post = client!.request('POST', '/whip', token: _token);
      for (var i = 0; i < 100 && deferred.creates.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(deferred.creates, hasLength(1));

      await localServer.stop();
      final session = _FakeSession('v=0\r\nanswer\r\n');
      deferred.creates.single.complete(session);
      try {
        final response = await post;
        await _bodyOf(response);
      } on Object {
        // 停止で接続が切られるのは想定どおり。
      }
      await Future<void>.delayed(Duration.zero);
      expect(session.closeCalls, 1);
    });

    test('stop は接続中のセッションも閉じる', () async {
      await startServer();
      final created = await client!.request('POST', '/whip', token: _token);
      await _bodyOf(created);
      await server!.stop();
      expect(factory!.sessions.single.closeCalls, 1);
    });

    test('stop は同期的に待受けを落とし、停止中の POST は 503', () async {
      final slowSession = _SlowCloseSession('v=0\r\nanswer\r\n');
      final localServer = WhipServer(
        config: const WhipConfig(port: 0, token: _token),
        sessionFactory: _FixedFactory(slowSession),
      );
      await localServer.start();
      server = localServer;
      client = await _Client.connect(localServer.boundPort!);
      final created = await client!.request('POST', '/whip', token: _token);
      await _bodyOf(created);

      final stopping = localServer.stop();
      expect(localServer.boundPort, isNull);
      // セッションの close が終わるまで stop は完了しない。
      final response = await client!.request('POST', '/whip', token: _token);
      expect(response.statusCode, HttpStatus.serviceUnavailable);
      await _bodyOf(response);
      slowSession.releaseClose();
      await stopping;
      expect(slowSession.closeCalls, 1);
    });

    test('bind 中の stop はバインドしたサーバーを残さない', () async {
      final squatter = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = squatter.port;
      await squatter.close();
      final localServer = WhipServer(
        config: WhipConfig(port: port, token: _token),
        sessionFactory: _FakeFactory(),
      );
      final starting = localServer.start();
      final stopping = localServer.stop();
      await stopping;
      await starting;
      expect(localServer.boundPort, isNull);
      // 新しいサーバーが残っていれば同じポートをバインドできない。
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      await probe.close();
    });

    test('停止処理中に start を呼ぶと停止完了後に待ち受ける', () async {
      final slowSession = _SlowCloseSession('v=0\r\nanswer\r\n');
      final localServer = WhipServer(
        config: const WhipConfig(port: 0, token: _token),
        sessionFactory: _FixedFactory(slowSession),
      );
      await localServer.start();
      server = localServer;
      client = await _Client.connect(localServer.boundPort!);
      final created = await client!.request('POST', '/whip', token: _token);
      await _bodyOf(created);

      final stopping = localServer.stop();
      final starting = localServer.start();
      slowSession.releaseClose();
      await stopping;
      await starting;
      expect(localServer.boundPort, isNotNull);
    });

    test('同時処理リクエスト数が上限を超えると 503', () async {
      final deferred = _DeferredFactory();
      final localServer = WhipServer(
        config: const WhipConfig(port: 0, token: _token),
        sessionFactory: deferred,
        maxConcurrentRequests: 1,
      );
      await localServer.start();
      server = localServer;
      client = await _Client.connect(localServer.boundPort!);
      final first = client!.request('POST', '/whip', token: _token);
      for (var i = 0; i < 100 && deferred.creates.isEmpty; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final second = await client!.request('POST', '/whip', token: _token);
      expect(second.statusCode, HttpStatus.serviceUnavailable);
      await _bodyOf(second);
      deferred.creates.single.complete(_FakeSession('v=0\r\nanswer\r\n'));
      final firstResponse = await first;
      expect(firstResponse.statusCode, HttpStatus.created);
      await _bodyOf(firstResponse);
    });

    test('localhost 以外では待ち受けない', () async {
      await startServer();
      final port = server!.boundPort!;
      final others = (await NetworkInterface.list())
          .expand((i) => i.addresses)
          .where((a) => !a.isLoopback)
          .toList();
      if (others.isEmpty) return;
      final probe = HttpClient();
      probe.connectionTimeout = const Duration(seconds: 2);
      addTearDown(() => probe.close(force: true));
      for (final address in others) {
        await expectLater(
          probe
              .openUrl(
                'POST',
                Uri.parse('http://${address.address}:$port/whip'),
              )
              .then((request) => request.close()),
          throwsA(isA<SocketException>()),
        );
      }
    });
  });

  group('ログ', () {
    test('トークンはログへ出ない', () async {
      final records = <String>[];
      Logger.root.level = Level.ALL;
      final subscription = Logger.root.onRecord.listen((r) {
        records.add(
          '${r.level.name} ${r.loggerName}: ${r.message} ${r.error ?? ''}',
        );
      });
      addTearDown(subscription.cancel);
      await startServer();
      await client!.request('POST', '/whip');
      final created = await client!.request('POST', '/whip', token: _token);
      final location = created.headers.value(HttpHeaders.locationHeader)!;
      await _bodyOf(created);
      await client!.request('DELETE', location, token: _token);
      await Future<void>.delayed(Duration.zero);
      await server!.stop();
      expect(records, isNotEmpty);
      final joined = records.join('\n');
      expect(joined, isNot(contains(_token)));
      final sessionId = location.substring('/whip/'.length);
      expect(joined, isNot(contains(sessionId)));
    });

    test('不正なオファーの本文 (SDP) はログへ出さない', () async {
      final records = <String>[];
      Logger.root.level = Level.ALL;
      final subscription = Logger.root.onRecord.listen((r) {
        records.add('${r.message} ${r.error ?? ''}');
      });
      addTearDown(subscription.cancel);
      await startServer(
        whipFactory: _ThrowingFactory(
          const FormatException('bad SDP SECRET-SDP-MARKER'),
        ),
      );
      final response = await client!.request(
        'POST',
        '/whip',
        token: _token,
        body: 'v=0\r\nSECRET-SDP-MARKER\r\n',
      );
      expect(response.statusCode, HttpStatus.badRequest);
      await _bodyOf(response);
      expect(records.join('\n'), isNot(contains('SECRET-SDP-MARKER')));
    });
  });
}
