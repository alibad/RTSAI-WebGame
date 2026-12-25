import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rtsai_mobile/benchmark.dart';
import 'package:rtsai_mobile/game_server.dart';
import 'package:rtsai_mobile/main.dart';

const headers = '''/*
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp
  Cross-Origin-Resource-Policy: same-origin
/index.html
  Cache-Control: no-cache
/rt-abc123/*
  Cache-Control: public, max-age=31536000, immutable
  Content-Encoding: br
/data-def456/public/audio/*.wav
  Content-Encoding: br
  Content-Type: application/octet-stream
''';

void main() {
  test('header rules match the CDN build', () {
    final rules = parseHeaderRules(headers);
    final rt = headersFor(rules, '/rt-abc123/public/aot/_framework/dotnet.native.wasm');
    expect(rt['Content-Encoding'], 'br');
    expect(rt['Cross-Origin-Embedder-Policy'], 'require-corp');
    expect(headersFor(rules, '/index.html')['Cache-Control'], 'no-cache');
    expect(headersFor(rules, '/data-def456/public/audio/x.wav')['Content-Type'], 'application/octet-stream');
    expect(headersFor(rules, '/assets/app.js').containsKey('Content-Encoding'), isFalse);
  });

  test('byte ranges', () {
    expect(parseRange('bytes=0-99', 1000), (0, 99));
    expect(parseRange('bytes=900-', 1000), (900, 999));
    expect(parseRange('bytes=-100', 1000), (900, 999));
    expect(parseRange('bytes=2000-', 1000), isNull);
    expect(parseRange(null, 1000), isNull);
  });

  test('passes the website\'s feedback API on to rtsai.net with the player\'s token, and nothing else', () async {
    final dir = await Directory.systemTemp.createTemp('game');
    File('${dir.path}/index.html').writeAsStringSync('<!doctype html>');
    final server = GameServer(dir);
    final calls = <(String, String?, String)>[];
    server.post = (path, auth, type, body) async {
      calls.add((path, auth, utf8.decode(body)));
      return (200, 'application/json', utf8.encode('{"receipt":"RTS-1"}'));
    };
    final origin = await server.start(port: 0);
    final client = HttpClient();
    try {
      final req = await client.postUrl(origin.resolve('api/feedback'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer t0k');
      req.headers.contentType = ContentType.json;
      req.write('{"description":"hello there"}');
      final res = await req.close();
      expect(res.statusCode, 200);
      expect(await utf8.decoder.bind(res).join(), '{"receipt":"RTS-1"}');
      expect(calls.single, ('/api/feedback', 'Bearer t0k', '{"description":"hello there"}'));
      final other = await (await client.postUrl(origin.resolve('api/admin'))).close();
      expect(other.statusCode, HttpStatus.methodNotAllowed);
      await other.drain<void>();
      expect(calls.length, 1);
    } finally {
      client.close();
      await server.stop();
    }
  });

  test('serves files with isolation, brotli marks and ranges', () async {
    final dir = await Directory.systemTemp.createTemp('game');
    File('${dir.path}/_headers').writeAsStringSync(headers);
    File('${dir.path}/index.html').writeAsStringSync('<!doctype html><title>t</title>');
    Directory('${dir.path}/rt-abc123').createSync();
    File('${dir.path}/rt-abc123/dotnet.wasm').writeAsBytesSync(List.generate(1000, (i) => i % 256));
    final server = GameServer(dir);
    final origin = await server.start();
    final client = HttpClient();
    try {
      final index = await (await client.getUrl(origin)).close();
      expect(index.statusCode, 200);
      expect(index.headers.value('cross-origin-opener-policy'), 'same-origin');
      expect(index.headers.contentType?.mimeType, 'text/html');
      await index.drain<void>();

      final req = await client.getUrl(origin.resolve('rt-abc123/dotnet.wasm'));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=10-19');
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final part = await req.close();
      expect(part.statusCode, 206);
      expect(part.headers.value('content-encoding'), 'br');
      expect(part.headers.value('content-range'), 'bytes 10-19/1000');
      expect(part.headers.contentType?.mimeType, 'application/wasm');

      final missing = await (await client.getUrl(origin.resolve('nope.js'))).close();
      expect(missing.statusCode, 404);
      await missing.drain<void>();
    } finally {
      client.close(force: true);
      await server.stop();
      dir.deleteSync(recursive: true);
    }
  });

  test('the bundled game gets the phone garbage collector limit unless told otherwise', () {
    final url = Uri.parse('http://127.0.0.1:1/?profile=public');
    expect(withGc(url, 'bundled', bundled: true).$1.queryParameters, {'profile': 'public', 'gc': bundledGc, 'art': bundledArt});
    expect(withGc(url, 'bundled', bundled: true, gc: 'soft-heap-limit=200m').$1.queryParameters['gc'], 'soft-heap-limit=200m');
    expect(withGc(url, 'live').$1, url);
  });

  test('the page keeps one address across launches, and still starts when the port is taken', () async {
    final dir = await Directory.systemTemp.createTemp('rtsai');
    addTearDown(() => dir.delete(recursive: true));
    // A free port, not homePort: the app running in a simulator on this Mac holds that one.
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    final first = GameServer(dir);
    expect((await first.start(port: port)).port, port);
    final second = GameServer(dir);
    expect((await second.start(port: port)).port, isNot(port));
    await second.stop();
    await first.stop();
    final again = GameServer(dir);
    expect((await again.start(port: port)).port, port);
    await again.stop();
  });

  test('summary verdicts', () {
    List<Map<String, dynamic>> samples(num fps, num tick, num mb) =>
        [for (var t = 1; t <= 20; t++) {'t': t, 'fps': fps, 'simTickMs': tick, 'wasmMB': mb, 'lateTicks': 0}];
    expect(ScenarioSummary.from({'scenario': 'a', 'samples': samples(58, 6, 330)}).verdict, 'borderline');
    expect(ScenarioSummary.from({'scenario': 'b', 'samples': samples(60, 6, 280)}).verdict, 'good');
    expect(ScenarioSummary.from({'scenario': 'c', 'samples': samples(15, 45, 500)}).verdict, 'too heavy');
    expect(ScenarioSummary.from({'scenario': 'd', 'error': 'boom'}).verdict, 'failed');
  });
}
