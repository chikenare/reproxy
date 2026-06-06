import 'package:reproxy/reproxy.dart';
import 'package:test/test.dart';

void main() {
  group('ProxySource', () {
    test('round-trips target and headers through a token', () {
      final source = ProxySource(
        target: 'https://host.tld/path/master.m3u8?x=1',
        headers: {'Referer': 'https://host.tld', 'X-Tóken': 'áéí & =?'},
      );

      final decoded = ProxySource.decode(source.encode());

      expect(decoded.target, source.target);
      expect(decoded.headers, source.headers);
    });

    test('defaults to no headers', () {
      final decoded =
          ProxySource.decode(ProxySource(target: '/tmp/a.mp4').encode());
      expect(decoded.headers, isEmpty);
    });

    test('classifies remote vs local targets', () {
      expect(ProxySource(target: 'http://x/a').isRemote, isTrue);
      expect(ProxySource(target: 'https://x/a').isRemote, isTrue);
      expect(ProxySource(target: '/storage/video.mp4').isRemote, isFalse);
    });

    test('rejects malformed tokens', () {
      expect(() => ProxySource.decode('not-base64!!'),
          throwsA(isA<FormatException>()));
    });
  });
}
