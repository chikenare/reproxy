import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';

import '../proxy_source.dart';
import 'hls_rewriter.dart';

/// Headers forwarded from the client to the upstream so range requests and
/// conditional/cache validation keep working through the proxy.
const _forwardedRequestHeaders = [
  'range',
  'if-range',
  'if-modified-since',
  'if-none-match',
];

/// Hop-by-hop headers that must not be copied from the upstream response.
const _hopByHopHeaders = {
  'transfer-encoding',
  'connection',
  'keep-alive',
  'proxy-authenticate',
  'proxy-authorization',
  'te',
  'trailer',
  'upgrade',
};

const _maxRedirects = 5;

/// Proxies a remote [src]. HLS manifests are buffered and rewritten so their
/// children flow back through the proxy; everything else is streamed through
/// untouched, preserving range/seek support.
Future<Response> handleRemote(
  Request request,
  ProxySource src,
  http.Client client,
) async {
  // Follow redirects manually so we know the *final* URL: HLS children are
  // relative to wherever the manifest actually resolved, not the original URL.
  final (response, effectiveUrl) = await _send(request, src, client);

  final contentType = response.headers['content-type'] ?? '';
  final isHls =
      contentType.contains('mpegurl') || _looksLikeHls(effectiveUrl.path);

  if (isHls && request.method != 'HEAD') {
    final bytes = await response.stream.toBytes();
    final text = utf8.decode(bytes, allowMalformed: true);
    final body = utf8.encode(rewriteHls(effectiveUrl, src.headers, text));
    final headers = _sanitize(response.headers)
      ..remove('content-encoding')
      ..['content-length'] = '${body.length}';
    return Response(response.statusCode, body: body, headers: headers);
  }

  return Response(
    response.statusCode,
    body: response.stream,
    headers: _sanitize(response.headers),
  );
}

/// Sends [request] to [src], following redirects manually and returning the
/// final response together with the URL it resolved to.
Future<(http.StreamedResponse, Uri)> _send(
  Request request,
  ProxySource src,
  http.Client client,
) async {
  var url = Uri.parse(src.target);

  for (var hop = 0; hop <= _maxRedirects; hop++) {
    final upstream = http.Request(request.method, url)
      ..followRedirects = false
      ..headers.addAll(src.headers);

    for (final name in _forwardedRequestHeaders) {
      final value = request.headers[name];
      if (value != null) upstream.headers[name] = value;
    }

    final response = await client.send(upstream);
    final location = response.headers['location'];
    if (response.isRedirect && location != null) {
      await response.stream.drain<void>();
      url = url.resolve(location);
      continue;
    }
    return (response, url);
  }

  throw http.ClientException('Too many redirects', Uri.parse(src.target));
}

bool _looksLikeHls(String path) {
  final lower = path.toLowerCase();
  return lower.endsWith('.m3u8') || lower.endsWith('.m3u');
}

/// Copies upstream headers, dropping hop-by-hop ones. The `http` package
/// transparently decompresses gzip, so when `content-encoding` is present the
/// declared length no longer matches the (decoded) body: drop both and let the
/// server frame the response.
Map<String, String> _sanitize(Map<String, String> upstream) {
  final headers = <String, String>{};
  upstream.forEach((key, value) {
    if (!_hopByHopHeaders.contains(key.toLowerCase())) {
      headers[key] = value;
    }
  });
  if (headers.containsKey('content-encoding')) {
    headers.remove('content-encoding');
    headers.remove('content-length');
  }
  return headers;
}
