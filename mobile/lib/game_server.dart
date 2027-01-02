// A loopback web server for the bundled game, behaving like the CDN the web game is served from: the build's own
// header rules (_headers: COOP/COEP for cross-origin isolation, Content-Encoding: br for the precompressed runtime,
// bundle and sprite sheets), byte ranges (the audio pack is read by range), and a content type per extension.
// 127.0.0.1 is a secure context, so the page can be cross-origin isolated (SharedArrayBuffer) as on rtsai.net/play.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class HeaderRule {
  HeaderRule(this.pattern, this.headers);
  final RegExp pattern;
  final List<MapEntry<String, String>> headers;
}

/// Parses a Netlify/Cloudflare `_headers` file: "/pattern" lines, then indented "Key: value" lines.
List<HeaderRule> parseHeaderRules(String text) {
  final rules = <HeaderRule>[];
  for (final line in text.split(RegExp(r'\r?\n'))) {
    if (line.trim().isEmpty) continue;
    if (!line.startsWith(' ') && !line.startsWith('\t')) {
      final escaped = line.trim().replaceAllMapped(RegExp(r'[.+?^${}()|[\]\\]'), (m) => '\\${m[0]}').replaceAll('*', '.*');
      rules.add(HeaderRule(RegExp('^$escaped\$'), []));
    } else if (rules.isNotEmpty) {
      final i = line.indexOf(':');
      if (i > 0) rules.last.headers.add(MapEntry(line.substring(0, i).trim(), line.substring(i + 1).trim()));
    }
  }
  return rules;
}

/// Every header the rules give a path, later rules overriding earlier ones for the same key.
Map<String, String> headersFor(List<HeaderRule> rules, String path) {
  final out = <String, String>{};
  for (final r in rules) {
    if (!r.pattern.hasMatch(path)) continue;
    for (final h in r.headers) {
      out.removeWhere((k, _) => k.toLowerCase() == h.key.toLowerCase());
      out[h.key] = h.value;
    }
  }
  return out;
}

const _mime = <String, String>{
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css',
  '.json': 'application/json', '.wasm': 'application/wasm', '.svg': 'image/svg+xml', '.png': 'image/png',
  '.jpg': 'image/jpeg', '.webp': 'image/webp', '.mp4': 'video/mp4', '.webm': 'video/webm', '.mp3': 'audio/mpeg',
  '.ogg': 'audio/ogg', '.wav': 'audio/wav', '.woff2': 'font/woff2', '.ico': 'image/x-icon', '.txt': 'text/plain',
};

String mimeFor(String path) {
  final dot = path.lastIndexOf('.');
  return dot < 0 ? 'application/octet-stream' : (_mime[path.substring(dot).toLowerCase()] ?? 'application/octet-stream');
}

/// Parses a single "bytes=a-b" range against a file length; null when absent or unsatisfiable.
(int, int)? parseRange(String? header, int length) {
  if (header == null) return null;
  final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
  if (m == null) return null;
  final a = m[1]!, b = m[2]!;
  int start, end;
  if (a.isEmpty) {
    if (b.isEmpty) return null;
    start = length - int.parse(b);
    end = length - 1;
  } else {
    start = int.parse(a);
    end = b.isEmpty ? length - 1 : int.parse(b);
  }
  if (start < 0) start = 0;
  if (end >= length) end = length - 1;
  if (start > end || start >= length) return null;
  return (start, end);
}

/// Where one of the game's files lies: a stretch of a file on disk.
typedef GameFile = ({File file, int start, int length});

/// Finds a file of the game by its path ("/index.html"); null when there is none.
typedef GameFiles = Future<GameFile?> Function(String path);

GameFiles folderFiles(Directory root) => (path) async {
      final file = File('${root.path}$path');
      return await file.exists() ? (file: file, start: 0, length: await file.length()) : null;
    };

const _assets = MethodChannel('rtsai/assets');

/// Android keeps the game inside the installed package (the install-time asset pack, android/game), uncompressed, so
/// its files are read in place instead of being copied out (MainActivity.kt says where each one starts).
Future<GameFile?> androidFiles(String path) async {
  final at = await _assets.invokeMapMethod<String, Object>('locate', {'path': 'game$path'});
  return at == null ? null : (file: File(at['file']! as String), start: at['start']! as int, length: at['length']! as int);
}

class GameServer {
  GameServer(Directory root) : files = folderFiles(root);
  GameServer.from(this.files);

  /// The built game (index.html, _headers, rt-*/, data-*/).
  final GameFiles files;
  HttpServer? _server;
  List<HeaderRule> _rules = const [];
  int bytesSent = 0;
  int requests = 0;

  Uri get origin => Uri.parse('http://127.0.0.1:${_server!.port}/');

  /// The page's saved data (campaign progress, settings, replays) belongs to its address, port included: a port that
  /// changed at every launch would lose it. Below the range systems hand out on their own (49152 and up).
  static const homePort = 41953;

  Future<Uri> start({int port = homePort}) async {
    if (_server != null) return origin;
    final headers = await files('/_headers');
    _rules = headers == null ? _defaultRules : parseHeaderRules(await utf8.decodeStream(headers.file.openRead(headers.start, headers.start + headers.length)));
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      // Taken by another app: play anyway, without the saved data this time.
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    _server!.autoCompress = false; // files the rules mark br are already compressed; never compress twice
    _server!.listen(_handle);
    return origin;
  }

  Future<void> stop() async => _server?.close(force: true);

  /// The website's APIs the page calls on its own origin (an --app page, tools/build-public.mjs), passed on to rtsai.net
  /// as they are: the player's sign-in token goes with them, so the website checks the player as it does on rtsai.net.
  static const siteApis = {'/api/feedback', '/api/event'};
  static final site = Uri.parse('https://rtsai.net');

  /// Sends the request to the website; tests replace it.
  Future<(int, String, List<int>)> Function(String path, String? auth, String? type, List<int> body) post = _post;

  static Future<(int, String, List<int>)> _post(String path, String? auth, String? type, List<int> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final out = await client.postUrl(site.resolve(path));
      if (auth != null) out.headers.set(HttpHeaders.authorizationHeader, auth);
      out.headers.set(HttpHeaders.contentTypeHeader, type ?? 'application/json');
      out.add(body);
      final back = await out.close();
      final bytes = await back.fold<List<int>>([], (a, b) => a..addAll(b));
      return (back.statusCode, back.headers.contentType?.toString() ?? 'application/json', bytes);
    } finally {
      client.close();
    }
  }

  Future<void> _api(HttpRequest req) async {
    final res = req.response;
    try {
      final body = await req.fold<List<int>>([], (a, b) => a..addAll(b));
      if (body.length > 1 << 20) {
        res.statusCode = HttpStatus.requestEntityTooLarge;
        return;
      }
      final (status, type, bytes) = await post(req.uri.path, req.headers.value(HttpHeaders.authorizationHeader),
          req.headers.value(HttpHeaders.contentTypeHeader), body);
      res.statusCode = status;
      res.headers.set(HttpHeaders.contentTypeHeader, type);
      res.add(bytes);
    } catch (_) {
      res.statusCode = HttpStatus.badGateway;
    } finally {
      await res.close();
    }
  }

  Future<void> _handle(HttpRequest req) async {
    if (req.method == 'POST' && siteApis.contains(req.uri.path)) return _api(req);
    final res = req.response;
    try {
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      var path = Uri.decodeComponent(req.uri.path);
      if (path.endsWith('/')) path = '${path}index.html';
      if (path.contains('..')) {
        res.statusCode = HttpStatus.forbidden;
        return;
      }
      final found = await files(path);
      if (found == null) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      final length = found.length;
      res.headers.set(HttpHeaders.contentTypeHeader, mimeFor(path));
      res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      headersFor(_rules, path).forEach(res.headers.set);
      final range = parseRange(req.headers.value(HttpHeaders.rangeHeader), length);
      var start = 0, end = length - 1;
      if (range != null) {
        (start, end) = range;
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$length');
      } else if (req.headers.value(HttpHeaders.rangeHeader) != null) {
        res.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
        return;
      }
      res.contentLength = length == 0 ? 0 : end - start + 1;
      requests++;
      if (req.method == 'HEAD' || length == 0) return;
      bytesSent += end - start + 1;
      await res.addStream(found.file.openRead(found.start + start, found.start + end + 1));
    } catch (_) {
      if (res.statusCode == HttpStatus.ok) res.statusCode = HttpStatus.internalServerError;
    } finally {
      await res.close();
    }
  }
}

/// Without a _headers file: only cross-origin isolation.
final _defaultRules = parseHeaderRules('/*\n  Cross-Origin-Opener-Policy: same-origin\n'
    '  Cross-Origin-Embedder-Policy: require-corp\n  Cross-Origin-Resource-Policy: same-origin\n');
