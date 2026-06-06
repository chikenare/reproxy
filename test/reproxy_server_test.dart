import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:reproxy/reproxy.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer upstream;
  late ReproxyServer proxy;
  late String upstreamBase;

  setUp(() async {
    // A fake origin server: an HLS manifest plus one segment.
    upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstreamBase = 'http://127.0.0.1:${upstream.port}';
    upstream.listen((req) async {
      final path = req.uri.path;
      if (path == '/go') {
        req.response.statusCode = HttpStatus.found; // 302
        req.response.headers.set('location', '/a/master.m3u8');
      } else if (path.endsWith('master.m3u8')) {
        req.response.headers.contentType =
            ContentType('application', 'vnd.apple.mpegurl');
        req.response.write('#EXTM3U\n#EXTINF:6,\nseg0.ts\n');
      } else if (path.endsWith('seg0.ts')) {
        req.response.headers.contentType = ContentType('video', 'mp2t');
        req.response.add([1, 2, 3, 4]);
      } else {
        req.response.statusCode = HttpStatus.notFound;
      }
      await req.response.close();
    });

    proxy = ReproxyServer();
    await proxy.start(port: 0, address: '127.0.0.1');
  });

  tearDown(() async {
    await proxy.stop();
    await upstream.close(force: true);
  });

  test('rewrites a remote HLS manifest to proxied children', () async {
    final url = proxy.proxyUrl(source: '$upstreamBase/master.m3u8');
    final res = await http.get(Uri.parse(url));

    expect(res.statusCode, 200);
    final lines = res.body.trim().split('\n');
    expect(lines.last, startsWith('/proxy?token='));

    // The rewritten segment line should fetch the real segment bytes.
    final segUrl = '${proxy.baseUrl}${lines.last}';
    final seg = await http.get(Uri.parse(segUrl));
    expect(seg.statusCode, 200);
    expect(seg.bodyBytes, [1, 2, 3, 4]);
  });

  test('serves a local file with range support', () async {
    final file = File(
        '${Directory.systemTemp.path}/reproxy_${DateTime.now().microsecondsSinceEpoch}.bin');
    addTearDown(() => file.delete());
    await file.writeAsBytes(List.generate(10, (i) => i));

    final url = proxy.proxyUrl(source: file.path);

    final full = await http.get(Uri.parse(url));
    expect(full.statusCode, 200);
    expect(full.headers['accept-ranges'], 'bytes');
    expect(full.bodyBytes.length, 10);

    final partial =
        await http.get(Uri.parse(url), headers: {'range': 'bytes=0-3'});
    expect(partial.statusCode, 206);
    expect(partial.headers['content-range'], 'bytes 0-3/10');
    expect(partial.bodyBytes, [0, 1, 2, 3]);
  });

  test('404 for a missing local file', () async {
    final url = proxy.proxyUrl(source: '/no/such/file.mp4');
    final res = await http.get(Uri.parse(url));
    expect(res.statusCode, 404);
  });

  test('400 for a missing token', () async {
    final res = await http.get(Uri.parse('${proxy.baseUrl}/proxy'));
    expect(res.statusCode, 400);
  });

  test('resolves HLS children against the post-redirect URL', () async {
    // /go redirects to /a/master.m3u8, whose `seg0.ts` must resolve to
    // /a/seg0.ts (the redirected directory), not the original /seg0.ts.
    final url = proxy.proxyUrl(source: '$upstreamBase/go');
    final res = await http.get(Uri.parse(url));
    expect(res.statusCode, 200);

    final childLine = res.body
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.startsWith('/proxy?token='));
    final token = Uri.parse(childLine).queryParameters['token']!;
    expect(ProxySource.decode(token).target, '$upstreamBase/a/seg0.ts');

    final seg = await http.get(Uri.parse('${proxy.baseUrl}$childLine'));
    expect(seg.statusCode, 200);
    expect(seg.bodyBytes, [1, 2, 3, 4]);
  });

  test('416 for an unsatisfiable range on a local file', () async {
    final file = File(
        '${Directory.systemTemp.path}/reproxy_416_${DateTime.now().microsecondsSinceEpoch}.bin');
    addTearDown(() => file.delete());
    await file.writeAsBytes(List.filled(4, 0));

    final url = proxy.proxyUrl(source: file.path);
    final res =
        await http.get(Uri.parse(url), headers: {'range': 'bytes=10-20'});
    expect(res.statusCode, 416);
    expect(res.headers['content-range'], 'bytes */4');
  });

  test('can be stopped and started again', () async {
    await proxy.stop();
    expect(proxy.isRunning, isFalse);
    await proxy.start(port: 0, address: '127.0.0.1');
    expect(proxy.isRunning, isTrue);

    final url = proxy.proxyUrl(source: '$upstreamBase/master.m3u8');
    final res = await http.get(Uri.parse(url));
    expect(res.statusCode, 200);
  });
}
