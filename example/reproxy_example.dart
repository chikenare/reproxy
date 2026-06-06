import 'package:reproxy/reproxy.dart';

Future<void> main() async {
  final proxy = ReproxyServer();

  // Bind to the device LAN IP on the default port. Pass `port:` / `address:`
  // to override either.
  await proxy.start();
  print('Proxy listening at ${proxy.baseUrl}');

  // A remote HLS stream that needs custom headers:
  final hlsUrl = proxy.proxyUrl(
    source: 'https://nukevideo-cdn.tibibyte.com/hls/01KTAWJFN00NN4096YK5EX9J66/657b34bf-3dc7-491e-810c-4961ea257a83/master.m3u8?__hdnea__=exp=1780695070~acl=/hls/01KTAWJFN00NN4096YK5EX9J66/*~ip=172.71.167.236~hmac=927fdbbc4af1b65d8e318083bf386e9d129630394088ea232f09daff669a27fe',
    headers: {
      // 'Referer': 'https://example.com',
      'User-Agent': 'Mozilla/5.0',
    },
  );
  print('HLS via proxy:  $hlsUrl');

  // A local file (served with range support):
  final fileUrl = proxy.proxyUrl(source: '/path/to/video.mp4');
  print('File via proxy: $fileUrl');

  // Hand either URL to your player/cast device, then when finished:
  // await proxy.stop();
}
