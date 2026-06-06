import 'package:http/http.dart' as http;
import 'package:reproxy/reproxy.dart';

/// Quick manual check: proxy a URL (or file path) passed as the first argument
/// and print what comes back through the proxy.
///
///   `dart run example/try_url.dart "<url-or-path>"`
Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    print('Usage: dart run example/try_url.dart "<url-or-path>" [header:value ...]');
    return;
  }

  final source = args.first;
  final headers = <String, String>{};
  for (final raw in args.skip(1)) {
    final i = raw.indexOf(':');
    if (i > 0) headers[raw.substring(0, i)] = raw.substring(i + 1).trim();
  }

  final proxy = ReproxyServer();
  // Bind locally so this works without a LAN; use the real device IP in apps.
  await proxy.start(port: 0, address: '127.0.0.1');
  print('Proxy at ${proxy.baseUrl}\n');

  final url = proxy.proxyUrl(source: source, headers: headers);
  print('Proxy URL:\n$url\n');

  final res = await http.get(Uri.parse(url));
  print('Status: ${res.statusCode}');
  print('Content-Type: ${res.headers['content-type']}');
  print('Bytes: ${res.bodyBytes.length}\n');

  final ct = res.headers['content-type'] ?? '';
  if (ct.contains('mpegurl') || source.contains('.m3u8')) {
    print('--- rewritten manifest ---');
    print(res.body);

    // Follow the first proxied child so we know the chain works end to end.
    final child = res.body
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.startsWith('/proxy?token='), orElse: () => '');
    if (child.isNotEmpty) {
      final childRes = await http.get(Uri.parse('${proxy.baseUrl}$child'));
      print('\n--- first child ---');
      print('Status: ${childRes.statusCode}, '
          'Content-Type: ${childRes.headers['content-type']}, '
          'Bytes: ${childRes.bodyBytes.length}');
    }
  } else {
    print('Accept-Ranges: ${res.headers['accept-ranges']}');
  }

  await proxy.stop();
}
