import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:salt_server/src/http/method_guard.dart';

/// `GET /` — serves the bundled web app (`public/index.html`) when present,
/// falling back to a small identity payload on API-only deployments. `HEAD /`
/// answers the same without a body (v138, 2026-12-09: a proxy's health check
/// or `curl -I` read the 405 as the app down).
Response onRequest(RequestContext context) {
  requireMethods(context, {HttpMethod.get, HttpMethod.head});
  final index = File('public/index.html');
  if (index.existsSync()) {
    return Response.bytes(
      body: index.readAsBytesSync(),
      headers: {
        HttpHeaders.contentTypeHeader: 'text/html; charset=utf-8',
      },
    );
  }
  return Response.json(body: {'name': 'salt_server'});
}
