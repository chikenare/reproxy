import 'package:reproxy/reproxy.dart';
import 'package:reproxy/src/handlers/hls_rewriter.dart';
import 'package:test/test.dart';

void main() {
  final base = Uri.parse('https://cdn.tld/a/b/master.m3u8');
  final headers = {'Referer': 'https://cdn.tld'};

  /// Extracts the decoded target from a rewritten `/proxy?token=...` line.
  String targetOf(String line) {
    final token = Uri.parse(line).queryParameters['token']!;
    return ProxySource.decode(token).target;
  }

  test('comment lines without URI are left untouched', () {
    const manifest = '#EXTM3U\n#EXT-X-VERSION:3';
    expect(rewriteHls(base, headers, manifest), manifest);
  });

  test('rewrites relative, parent-relative and absolute segments', () {
    const manifest = '#EXTM3U\n'
        '#EXTINF:6,\n'
        'seg0.ts\n'
        '#EXTINF:6,\n'
        '../c/seg1.ts\n'
        '#EXTINF:6,\n'
        'https://other.tld/seg2.ts';

    final lines = rewriteHls(base, headers, manifest).split('\n');

    expect(targetOf(lines[2]), 'https://cdn.tld/a/b/seg0.ts');
    expect(targetOf(lines[4]), 'https://cdn.tld/a/c/seg1.ts');
    expect(targetOf(lines[6]), 'https://other.tld/seg2.ts');
    expect(lines[2], startsWith('/proxy?token='));
  });

  test('rewrites root-relative variant playlists', () {
    const manifest = '#EXTM3U\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=1000\n'
        '/cdn/720p.m3u8';
    final lines = rewriteHls(base, headers, manifest).split('\n');
    expect(targetOf(lines[2]), 'https://cdn.tld/cdn/720p.m3u8');
  });

  test('rewrites URI attribute on EXT-X-KEY and preserves other attrs', () {
    const manifest = '#EXTM3U\n'
        '#EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x123';
    final line = rewriteHls(base, headers, manifest).split('\n')[1];

    expect(line, startsWith('#EXT-X-KEY:METHOD=AES-128,URI="/proxy?token='));
    expect(line, endsWith(',IV=0x123'));

    final uri = RegExp(r'URI="([^"]*)"').firstMatch(line)!.group(1)!;
    expect(targetOf(uri), 'https://cdn.tld/a/b/key.bin');
  });

  test('propagates headers into child tokens', () {
    final line = rewriteHls(base, headers, '#EXTM3U\nseg0.ts').split('\n')[1];
    final token = Uri.parse(line).queryParameters['token']!;
    expect(ProxySource.decode(token).headers, headers);
  });
}
