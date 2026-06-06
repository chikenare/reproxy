import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'cors_middleware.dart';
import 'handlers/file_handler.dart';
import 'handlers/remote_handler.dart';
import 'network_utils.dart';
import 'proxy_source.dart';

/// A local HTTP proxy that fronts remote URLs and local files behind a single
/// device-reachable address.
///
/// Pass any URL or file path (plus optional headers) to [proxyUrl] to get a
/// local URL that streams the resource. Remote HLS manifests are rewritten so
/// their child playlists/segments are fetched through the proxy too, carrying
/// the same headers. Everything else is streamed with range support.
///
/// ```dart
/// final proxy = ReproxyServer();
/// await proxy.start();
/// final url = proxy.proxyUrl(
///   source: 'https://host/master.m3u8',
///   headers: {'Referer': 'https://host'},
/// );
/// // ... hand `url` to a player ...
/// await proxy.stop();
/// ```
class ReproxyServer {
  ReproxyServer() {
    _router = Router()
      ..get('/proxy', _handleProxy)
      ..head('/proxy', _handleProxy);
  }

  static const defaultPort = 52345;

  late final Router _router;
  http.Client? _client;
  HttpServer? _server;

  /// Whether the proxy is currently listening.
  bool get isRunning => _server != null;

  /// The base URL the proxy is reachable at, e.g. `http://192.168.1.5:52345`.
  ///
  /// Throws [StateError] if the server has not been started.
  String get baseUrl {
    final server = _server;
    if (server == null) {
      throw StateError('ReproxyServer has not been started');
    }
    return 'http://${server.address.address}:${server.port}';
  }

  /// Starts listening.
  ///
  /// [port] defaults to [defaultPort] (use `0` for an OS-assigned port).
  /// [address] defaults to the device's LAN IP (see [deviceIp]).
  Future<void> start({int port = defaultPort, String? address}) async {
    if (isRunning) return;

    _client = http.Client();
    final bindAddress = address ?? await deviceIp();
    final handler = const Pipeline()
        .addMiddleware(corsMiddleware())
        .addHandler(_router.call);

    _server = await shelf_io.serve(
      handler,
      bindAddress,
      port,
      shared: true,
      poweredByHeader: null,
    );
  }

  /// Stops listening and releases resources.
  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _client?.close();
    _client = null;
  }

  /// Builds a local proxy URL for [source] (a remote URL or a file path),
  /// embedding [headers] in the token so they are sent when fetching it.
  String proxyUrl({
    required String source,
    Map<String, String> headers = const {},
  }) {
    final token = ProxySource(target: source, headers: headers).encode();
    return '$baseUrl/proxy?token=$token';
  }

  Future<Response> _handleProxy(Request request) async {
    final token = request.url.queryParameters['token'];
    if (token == null) {
      return Response.badRequest(body: 'Missing token query parameter');
    }

    final ProxySource source;
    try {
      source = ProxySource.decode(token);
    } on FormatException {
      return Response.badRequest(body: 'Invalid token');
    }

    final client = _client;
    if (client == null) {
      return Response.internalServerError(body: 'Proxy is not running');
    }

    return source.isRemote
        ? handleRemote(request, source, client)
        : handleFile(request, source);
  }
}
