import '../proxy_source.dart';

final _uriAttribute = RegExp(r'URI="([^"]*)"');

/// HLS tags whose `URI="..."` attribute points at another resource that must be
/// proxied (keys, renditions, init segments, I-frame playlists, etc.).
const _uriTags = [
  '#EXT-X-KEY:',
  '#EXT-X-SESSION-KEY:',
  '#EXT-X-MEDIA:',
  '#EXT-X-MAP:',
  '#EXT-X-I-FRAME-STREAM-INF:',
  '#EXT-X-PART:',
  '#EXT-X-PRELOAD-HINT:',
  '#EXT-X-RENDITION-REPORT:',
];

/// Rewrites an HLS manifest so every child resource (variant playlists,
/// segments, keys, maps) is fetched back through this proxy, carrying the same
/// [headers] as the parent manifest.
///
/// [base] is the absolute URL of the manifest, used to resolve relative
/// references. Emitted URLs are root-relative (`/proxy?token=...`) so the player
/// resolves them against the manifest URL (which is already the proxy),
/// regardless of the proxy's host/port.
String rewriteHls(Uri base, Map<String, String> headers, String body) {
  final lines = body.replaceAll('\r\n', '\n').split('\n');
  final out = <String>[];

  for (final line in lines) {
    final trimmed = line.trim();

    if (trimmed.isEmpty) {
      out.add(line);
      continue;
    }

    if (trimmed.startsWith('#')) {
      if (_uriTags.any(trimmed.startsWith)) {
        final match = _uriAttribute.firstMatch(trimmed);
        if (match != null) {
          final proxied = _childUrl(base, headers, match.group(1)!);
          out.add(trimmed.replaceFirst(_uriAttribute, 'URI="$proxied"'));
          continue;
        }
      }
      out.add(line);
      continue;
    }

    // A non-comment, non-empty line is a segment or sub-playlist reference.
    out.add(_childUrl(base, headers, trimmed));
  }

  return out.join('\n');
}

String _childUrl(Uri base, Map<String, String> headers, String ref) {
  final absolute = base.resolve(ref).toString();
  final token = ProxySource(target: absolute, headers: headers).encode();
  return '/proxy?token=$token';
}
