import 'dart:io';

import 'package:mime/mime.dart';
import 'package:shelf/shelf.dart';

import '../proxy_source.dart';

final _rangeHeader = RegExp(r'^bytes=(\d*)-(\d*)$');

/// Serves a local file referenced by [src], with HTTP range support so players
/// can seek. Responds with `206 Partial Content` for valid `Range` requests,
/// `416` for unsatisfiable ones, and `200` for full reads; `HEAD` returns
/// headers only.
Future<Response> handleFile(Request request, ProxySource src) async {
  final file = File(src.target);
  if (!await file.exists()) {
    return Response.notFound('File not found');
  }

  final length = await file.length();
  final contentType = lookupMimeType(src.target) ?? 'application/octet-stream';
  final baseHeaders = {
    'accept-ranges': 'bytes',
    'content-type': contentType,
  };

  if (request.method == 'HEAD') {
    return Response.ok(null, headers: {
      ...baseHeaders,
      'content-length': '$length',
    });
  }

  final range = _parseRange(request.headers['range'], length);

  switch (range) {
    case _Unsatisfiable():
      return Response(
        HttpStatus.requestedRangeNotSatisfiable,
        headers: {...baseHeaders, 'content-range': 'bytes */$length'},
      );
    case _Range(:final start, :final end):
      return Response(
        HttpStatus.partialContent,
        body: file.openRead(start, end + 1),
        headers: {
          ...baseHeaders,
          'content-length': '${end - start + 1}',
          'content-range': 'bytes $start-$end/$length',
        },
      );
    case null:
      return Response.ok(file.openRead(), headers: {
        ...baseHeaders,
        'content-length': '$length',
      });
  }
}

sealed class _RangeResult {}

/// A satisfiable inclusive byte range.
class _Range extends _RangeResult {
  _Range(this.start, this.end);
  final int start;
  final int end;
}

/// A syntactically valid but unsatisfiable range (→ `416`).
class _Unsatisfiable extends _RangeResult {}

/// Parses a single-range `Range` header.
///
/// Returns `null` when the header is absent or malformed (RFC says ignore it
/// and serve the full body), a [_Range] for a satisfiable range, or
/// [_Unsatisfiable] when the range is valid but lies outside the file.
_RangeResult? _parseRange(String? header, int length) {
  if (header == null) return null;

  final match = _rangeHeader.firstMatch(header.trim());
  if (match == null) return null;

  final rawStart = match.group(1)!;
  final rawEnd = match.group(2)!;

  int start;
  int end;
  if (rawStart.isEmpty) {
    // Suffix range: last N bytes.
    if (rawEnd.isEmpty) return null;
    final suffix = int.parse(rawEnd);
    if (suffix == 0) return _Unsatisfiable();
    start = suffix >= length ? 0 : length - suffix;
    end = length - 1;
  } else {
    start = int.parse(rawStart);
    if (start >= length) return _Unsatisfiable();
    end = rawEnd.isEmpty ? length - 1 : int.parse(rawEnd);
    if (end >= length) end = length - 1;
  }

  if (start > end) return _Unsatisfiable();
  return _Range(start, end);
}
