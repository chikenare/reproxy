import 'dart:convert';

/// A single proxy target: a remote URL or a local file path, together with the
/// headers that must be sent when fetching it.
///
/// Instances are serialized into an opaque, URL-safe [token] that travels in
/// the proxy URL. This keeps per-stream state (the headers in particular) out
/// of any shared/global field, so multiple streams can be proxied at once
/// without clobbering each other.
class ProxySource {
  ProxySource({required this.target, this.headers = const {}});

  /// A `http`/`https` URL or an absolute local file path.
  final String target;

  /// Headers to forward to [target] (e.g. `Referer`, `User-Agent`, cookies).
  final Map<String, String> headers;

  /// Whether [target] points at a remote URL rather than a local file.
  bool get isRemote =>
      target.startsWith('http://') || target.startsWith('https://');

  /// Encodes this source into a URL-safe token.
  String encode() {
    final json = jsonEncode({'t': target, 'h': headers});
    return base64Url.encode(utf8.encode(json));
  }

  /// Decodes a token produced by [encode].
  ///
  /// Throws [FormatException] if the token is malformed.
  static ProxySource decode(String token) {
    final json = utf8.decode(base64Url.decode(token));
    final map = jsonDecode(json);
    if (map is! Map || map['t'] is! String) {
      throw const FormatException('Invalid proxy token');
    }
    final rawHeaders = map['h'];
    return ProxySource(
      target: map['t'] as String,
      headers: rawHeaders is Map
          ? rawHeaders.map((k, v) => MapEntry('$k', '$v'))
          : const {},
    );
  }
}
